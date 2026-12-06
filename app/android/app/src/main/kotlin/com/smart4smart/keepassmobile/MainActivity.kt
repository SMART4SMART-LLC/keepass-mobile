package com.smart4smart.keepassmobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.os.PersistableBundle
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

open class MainActivity : FlutterFragmentActivity() {
    private lateinit var documents: DocumentsHandler

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        documents = DocumentsHandler(this)
        MethodChannel(messenger, "kpm/documents").setMethodCallHandler(documents)
        MethodChannel(messenger, "kpm/biometric").setMethodCallHandler(BiometricHandler(this))

        MethodChannel(messenger, "kpm/autofill").setMethodCallHandler { call, result ->
            when (call.method) {
                "setIndex" -> {
                    val list = (call.argument<List<Map<String, Any?>>>("items") ?: emptyList())
                        .map { AutofillIndex.itemOf(it) }
                    AutofillIndex.set(
                        list, (call.argument<Number>("deadline") ?: 0).toLong(),
                        call.argument<String>("name") ?: "", (call.argument<Number>("owner") ?: 0).toInt(),
                    )
                    result.success(null)
                }
                "touch" -> {
                    AutofillIndex.touch(
                        (call.argument<Number>("deadline") ?: 0).toLong(), (call.argument<Number>("owner") ?: 0).toInt()
                    )
                    result.success(null)
                }
                "clear" -> {
                    AutofillIndex.clear((call.argument<Number>("owner") ?: 0).toInt())
                    result.success(null)
                }
                "status" -> result.success(
                    mapOf(
                        "supported" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O),
                        "enabled" to KpmAutofillService.isEnabled(this),
                    )
                )
                "openSettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE)
                                .setData(Uri.parse("package:$packageName"))
                        )
                    } catch (e: Exception) {
                        startActivity(Intent(Settings.ACTION_SETTINGS))
                    }
                    result.success(null)
                }
                "request" -> result.success((this as? AutofillActivity)?.request())
                "choose" -> {
                    (this as? AutofillActivity)?.choose(
                        call.argument<String>("title") ?: "",
                        call.argument<String>("userName") ?: "",
                        call.argument<String>("password") ?: "",
                    )
                    result.success(null)
                }
                "chooseType" -> {
                    val item = call.argument<Map<String, Any?>>("item")
                    if (item != null) (this as? AutofillActivity)?.chooseType(AutofillIndex.itemOf(item))
                    result.success(null)
                }
                "cancel" -> {
                    (this as? AutofillActivity)?.cancel()
                    result.success(null)
                }
                "takePendingSave" -> {
                    val l = PendingSave.take()
                    result.success(
                        l?.let {
                            mapOf(
                                "userName" to it.userName,
                                "password" to it.password,
                                "domain" to it.domain,
                                "scheme" to it.scheme,
                                "package" to it.packageName,
                                "label" to it.label,
                            )
                        }
                    )
                }
                "setSaveOffer" -> {
                    getSharedPreferences(KpmAutofillService.PREFS, Context.MODE_PRIVATE).edit()
                        .putBoolean(KpmAutofillService.PREF_OFFER_SAVE, call.argument<Boolean>("on") ?: true)
                        .apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "kpm/autotype").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "keyboardEnabled" to KpmKeyboardService.isEnabled(this),
                        "keyboardSelected" to KpmKeyboardService.isSelected(this),
                        "accessibilitySupported" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
                        "accessibilityEnabled" to AutoType.accessibilityEnabled(this),
                    )
                )
                "openKeyboardSettings" -> {
                    startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
                    result.success(null)
                }
                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(null)
                }
                "showKeyboardPicker" -> {
                    getSystemService(InputMethodManager::class.java)?.showInputMethodPicker()
                    result.success(null)
                }
                // The entry of the entry screen: typed into the first other
                // app in which the keyboard or the accessibility service runs.
                "typeEntry" -> {
                    val item = call.argument<Map<String, Any?>>("item")
                    if (item != null) TypeTarget.set(AutofillIndex.itemOf(item), null)
                    result.success(null)
                }
                "setOptions" -> {
                    getSharedPreferences(KpmAutofillService.PREFS, Context.MODE_PRIVATE).edit()
                        .putBoolean(AutoType.PREF_SWITCH_BACK, call.argument<Boolean>("switchBack") ?: true)
                        .putBoolean(AutoType.PREF_SECURE, call.argument<Boolean>("secure") ?: true)
                        .apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "kpm/clipboard").setMethodCallHandler { call, result ->
            when (call.method) {
                "copy" -> {
                    copyToClipboard(call.argument<String>("text") ?: "", call.argument<Boolean>("sensitive") ?: true)
                    result.success(null)
                }
                "clear" -> {
                    clearClipboard()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "kpm/window").setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    if (call.argument<Boolean>("secure") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "moveToBack" -> {
                    moveTaskToBack(true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Activity results of the system file picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!documents.onActivityResult(requestCode, resultCode, data)) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    private fun copyToClipboard(text: String, sensitive: Boolean) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText(CLIP_LABEL, text)
        if (sensitive) {
            // ClipDescription.EXTRA_IS_SENSITIVE (Android 13); older versions
            // ignore the extra.
            clip.description.extras = PersistableBundle().apply {
                putBoolean("android.content.extra.IS_SENSITIVE", true)
            }
        }
        cm.setPrimaryClip(clip)
    }

    private fun clearClipboard() {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        // The description is not readable for an app in the background on
        // newer Android versions; then the clipboard is cleared anyway.
        val label = try {
            cm.primaryClipDescription?.label?.toString()
        } catch (e: Exception) {
            null
        }
        if (label != null && label != CLIP_LABEL) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            cm.clearPrimaryClip()
        } else {
            cm.setPrimaryClip(ClipData.newPlainText("", ""))
        }
    }

    companion object {
        const val CLIP_LABEL = "KeePass Mobile"
    }
}
