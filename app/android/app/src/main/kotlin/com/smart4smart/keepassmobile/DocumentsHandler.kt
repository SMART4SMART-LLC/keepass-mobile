package com.smart4smart.keepassmobile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.util.concurrent.Executors

/**
 * Files through the storage access framework: the system file picker, a
 * persisted access right for each selected file, and full reads and writes.
 */
class DocumentsHandler(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var pendingWritable = true

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> pick(result, call.argument<Boolean>("writable") ?: true)
            "create" -> create(result, call.argument<String>("name") ?: "file")
            "read" -> background(result) { read(Uri.parse(call.argument<String>("uri"))) }
            "write" -> background(result) {
                write(Uri.parse(call.argument<String>("uri")), call.argument<ByteArray>("data") ?: ByteArray(0))
                null
            }
            "hasPermission" -> {
                val uri = call.argument<String>("uri")
                result.success(activity.contentResolver.persistedUriPermissions.any { it.uri.toString() == uri })
            }
            "release" -> {
                val uri = Uri.parse(call.argument<String>("uri"))
                try {
                    activity.contentResolver.releasePersistableUriPermission(
                        uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                } catch (_: SecurityException) {
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun pick(result: MethodChannel.Result, writable: Boolean) {
        if (pending != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        pending = result
        pendingWritable = writable
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            if (writable) addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQUEST_OPEN)
    }

    private fun create(result: MethodChannel.Result, name: String) {
        if (pending != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        pending = result
        pendingWritable = true
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQUEST_CREATE)
    }

    /** Returns true when the result was for this handler. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_OPEN && requestCode != REQUEST_CREATE) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        takePermission(uri, pendingWritable)
        result.success(mapOf("uri" to uri.toString(), "name" to displayName(uri)))
        return true
    }

    private fun takePermission(uri: Uri, writable: Boolean) {
        val rw = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        try {
            activity.contentResolver.takePersistableUriPermission(
                uri, if (writable) rw else Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
        } catch (_: SecurityException) {
            // The provider does not grant a write right: keep read only.
            try {
                activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
            }
        }
    }

    private fun displayName(uri: Uri): String {
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val s = c.getString(0)
                    if (!s.isNullOrEmpty()) return s
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: "database"
    }

    private fun read(uri: Uri): ByteArray {
        val stream = activity.contentResolver.openInputStream(uri) ?: throw FileNotFoundException("no stream")
        return stream.use { it.readBytes() }
    }

    private fun write(uri: Uri, data: ByteArray) {
        // "wt": write and truncate the old content.
        val stream = activity.contentResolver.openOutputStream(uri, "wt") ?: throw FileNotFoundException("no stream")
        stream.use {
            it.write(data)
            it.flush()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val r = work()
                main.post { result.success(r) }
            } catch (e: SecurityException) {
                main.post { result.error("noPermission", e.toString(), null) }
            } catch (e: FileNotFoundException) {
                main.post { result.error("notFound", e.toString(), null) }
            } catch (e: Exception) {
                main.post { result.error("io", e.toString(), null) }
            }
        }
    }

    companion object {
        const val REQUEST_OPEN = 7101
        const val REQUEST_CREATE = 7102
    }
}
