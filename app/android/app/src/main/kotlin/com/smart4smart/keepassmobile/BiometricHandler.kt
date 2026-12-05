package com.smart4smart.keepassmobile

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Biometric unlock: a secret (the master password) is encrypted with an
 * AES-GCM key of the Android key store. The key can be used only after a
 * strong biometric check, and a new enrollment makes it invalid.
 */
class BiometricHandler(private val activity: FragmentActivity) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "encrypt" -> encrypt(call.argument<ByteArray>("data") ?: ByteArray(0), call.argument<String>("title") ?: "", result)
            "decrypt" -> decrypt(call.argument<ByteArray>("blob") ?: ByteArray(0), call.argument<String>("title") ?: "", result)
            "reset" -> {
                deleteKey()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun status(): String = when (BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG)) {
        BiometricManager.BIOMETRIC_SUCCESS -> "available"
        BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "notEnrolled"
        BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE, BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE -> "noHardware"
        else -> "unavailable"
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun getOrCreateKey(): SecretKey {
        val ks = keyStore()
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .build()
        gen.init(spec)
        return gen.generateKey()
    }

    private fun deleteKey() {
        try {
            keyStore().deleteEntry(KEY_ALIAS)
        } catch (_: Exception) {
        }
    }

    private fun encrypt(data: ByteArray, title: String, result: MethodChannel.Result) {
        val cipher: Cipher
        try {
            cipher = Cipher.getInstance(TRANSFORMATION)
            try {
                cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
            } catch (e: KeyPermanentlyInvalidatedException) {
                deleteKey()
                cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
            }
        } catch (e: Exception) {
            result.error("keystore", e.toString(), null)
            return
        }
        prompt(title, cipher, result) { c ->
            val ct = c.doFinal(data)
            val iv = c.iv
            byteArrayOf(iv.size.toByte()) + iv + ct
        }
    }

    private fun decrypt(blob: ByteArray, title: String, result: MethodChannel.Result) {
        if (blob.isEmpty() || blob[0] < 12 || blob.size < 1 + blob[0]) {
            result.error("invalid", "bad blob", null)
            return
        }
        val ivLen = blob[0].toInt()
        val iv = blob.copyOfRange(1, 1 + ivLen)
        val ct = blob.copyOfRange(1 + ivLen, blob.size)
        val cipher: Cipher
        try {
            val key = keyStore().getKey(KEY_ALIAS, null) as? SecretKey
            if (key == null) {
                result.error("invalidated", "no key", null)
                return
            }
            cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        } catch (e: KeyPermanentlyInvalidatedException) {
            deleteKey()
            result.error("invalidated", e.toString(), null)
            return
        } catch (e: Exception) {
            result.error("keystore", e.toString(), null)
            return
        }
        prompt(title, cipher, result) { c -> c.doFinal(ct) }
    }

    private fun prompt(title: String, cipher: Cipher, result: MethodChannel.Result, work: (Cipher) -> ByteArray) {
        var answered = false
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                if (answered) return
                answered = true
                val c = r.cryptoObject?.cipher
                if (c == null) {
                    result.error("failed", "no cipher", null)
                    return
                }
                try {
                    result.success(work(c))
                } catch (e: Exception) {
                    result.error("failed", e.toString(), null)
                }
            }

            override fun onAuthenticationError(code: Int, msg: CharSequence) {
                if (answered) return
                answered = true
                val canceled = code == BiometricPrompt.ERROR_USER_CANCELED ||
                    code == BiometricPrompt.ERROR_NEGATIVE_BUTTON || code == BiometricPrompt.ERROR_CANCELED
                result.error(if (canceled) "canceled" else "failed", msg.toString(), null)
            }
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setNegativeButtonText("Use password")
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
            .authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    companion object {
        const val KEY_ALIAS = "kpm_biometric_unlock"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
    }
}
