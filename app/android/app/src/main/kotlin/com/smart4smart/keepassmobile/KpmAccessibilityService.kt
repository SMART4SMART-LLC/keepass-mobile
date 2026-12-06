package com.smart4smart.keepassmobile

import android.accessibilityservice.AccessibilityButtonController
import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.InputMethod
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inputmethod.EditorInfo
import android.widget.Toast
import androidx.annotation.RequiresApi
import java.util.Locale

/**
 * The accessibility service: the phone form of the KeePass auto-type hot
 * key. The user presses the accessibility button of Android; the service
 * finds the entry for the app (or the web page) in front and types its key
 * sequence into the input field in focus.
 *
 * It asks for no accessibility events. It reads the screen only after the
 * button was pressed: the package name, the address bar of a known browser
 * and the input fields. The app keyboard also asks it for the address bar
 * of a known browser when it opens there. It stores nothing and logs no
 * field value. It needs Android 13, where a service has its own input
 * connection: Android tells it which input field has the focus, and the
 * service uses that only while it types a sequence.
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class KpmAccessibilityService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())

    /** The app for which the user selects an entry in the app window, and the start of that wait. */
    private var pendingPkg: String? = null
    private var pendingSince = 0L

    /** Number of the current request; a newer request ends the waits of an older one. */
    private var request = 0

    private val conn = object : EditorConn {
        private fun ic() = inputMethod?.takeIf { it.currentInputStarted }?.currentInputConnection

        override fun info(): EditorInfo? = if (ic() == null) null else inputMethod?.currentInputEditorInfo

        override fun commit(text: String): Boolean {
            (ic() ?: return false).commitText(text, 1, null)
            return true
        }

        override fun key(code: Int): Boolean {
            val c = ic() ?: return false
            val t = SystemClock.uptimeMillis()
            val flags = KeyEvent.FLAG_SOFT_KEYBOARD or KeyEvent.FLAG_KEEP_TOUCH_MODE
            c.sendKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_DOWN, code, 0, 0, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, flags))
            c.sendKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_UP, code, 0, 0, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, flags))
            return true
        }

        override fun action(id: Int): Boolean {
            (ic() ?: return false).performEditorAction(id)
            return true
        }

        override fun selectAll(): Boolean {
            (ic() ?: return false).performContextMenuAction(android.R.id.selectAll)
            return true
        }
    }
    private val out = TypeOutput(conn)

    /** True when an input field of the app [pkg] takes input. Nothing is typed into another app. */
    private fun readyFor(pkg: String): Boolean = out.ready() && conn.info()?.packageName == pkg

    private val runner = SequenceRunner(out, handler) { ok, message ->
        Log.d(TAG, "sequence done: ok=$ok")
        if (message != null) toast(message)
    }

    private val buttonCallback = object : AccessibilityButtonController.AccessibilityButtonCallback() {
        override fun onClicked(controller: AccessibilityButtonController) = onButton()
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        // No events: the service works only after the button was pressed.
        serviceInfo = serviceInfo?.apply { eventTypes = 0 }
        accessibilityButtonController.registerAccessibilityButtonCallback(buttonCallback, handler)
        TypeTarget.onSet = { pkg -> handler.post { onTargetSet(pkg) } }
        instance = this
        Log.d(TAG, "connected")
    }

    override fun onUnbind(intent: Intent?): Boolean {
        release()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    private fun release() {
        if (instance === this) {
            instance = null
            TypeTarget.onSet = null
        }
        runner.cancel()
        handler.removeCallbacksAndMessages(null)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    override fun onCreateInputMethod(): InputMethod = object : InputMethod(this) {
        override fun onStartInput(attribute: EditorInfo, restarting: Boolean) {
            super.onStartInput(attribute, restarting)
            runner.fieldChanged()
        }
    }

    private fun toast(text: String) = Toast.makeText(this, text, Toast.LENGTH_LONG).show()

    /** The accessibility button was pressed. */
    private fun onButton() {
        if (runner.running) return
        request++
        pendingPkg = null
        val root = rootInActiveWindow
        val pkg = root?.packageName?.toString()
        if (root == null || pkg.isNullOrEmpty() || pkg == packageName) {
            toast("Open the login form of the other app, then press the button.")
            return
        }
        val items = AutofillIndex.current()
        val host = hostOf(root, pkg)
        Log.d(TAG, "button: package=$pkg host=${host != null} unlocked=${items != null}")
        var item = if (items == null) null else TypeTarget.forPackage(pkg, packageName)
        var several = false
        if (item == null && items != null) {
            val m = AutoType.matches(items, pkg, host)
            if (m.size == 1) item = m[0] else several = m.size > 1
        }
        if (item != null) {
            type(item, pkg)
            return
        }
        // The user selects the entry: in a short list when the index has
        // several, else in the app window (unlock, search, select).
        pendingPkg = pkg
        pendingSince = SystemClock.elapsedRealtime()
        try {
            startActivity(
                if (several) TypePickActivity.intent(this, pkg, host)
                else AutofillActivity.typeIntent(this, pkg, host, forService = true)
            )
        } catch (e: Exception) {
            Log.w(TAG, "selection window: $e")
            pendingPkg = null
            toast("The app could not be opened.")
        }
    }

    /** The user selected an entry. When this service asked for it, it types after the other app is back. */
    private fun onTargetSet(pkg: String?) {
        val wanted = pendingPkg ?: return
        pendingPkg = null
        if (pkg != wanted || SystemClock.elapsedRealtime() - pendingSince > TypeTarget.LIFETIME_MS) return
        val id = ++request
        waitFor(id, RETURN_WAIT_MS, { rootInActiveWindow?.packageName?.toString() == wanted }) { back ->
            val item = if (back) TypeTarget.forPackage(wanted, packageName) else null
            // The field of the other app gets its input back a moment later.
            if (item != null) handler.postDelayed({ if (id == request) type(item, wanted) }, FOCUS_MS)
        }
    }

    /** Calls [then] with true as soon as [test] holds, or with false after [timeoutMs]. */
    private fun waitFor(id: Int, timeoutMs: Long, test: () -> Boolean, then: (Boolean) -> Unit) {
        val end = SystemClock.uptimeMillis() + timeoutMs
        val check = object : Runnable {
            override fun run() {
                if (id != request) return
                when {
                    test() -> then(true)
                    SystemClock.uptimeMillis() >= end -> then(false)
                    else -> handler.postDelayed(this, POLL_MS)
                }
            }
        }
        check.run()
    }

    /** Types the sequence of [item] into the app [pkg], which is in front. */
    private fun type(item: AutofillIndex.Item, pkg: String) {
        when {
            item.seq == AutofillIndex.SEQ_OFF -> return toast(AutoType.MSG_OFF)
            item.seq != AutofillIndex.SEQ_OK -> return toast(AutoType.MSG_UNSUPPORTED)
        }
        if (inputMethod == null) return toast("The input connection of Android is not ready.")
        val id = ++request
        if (!readyFor(pkg)) {
            // No field of the app has the input: its user name field (else
            // its first input field) gets the focus.
            val root = rootInActiveWindow?.takeIf { it.packageName?.toString() == pkg } ?: return toast(NO_FIELD)
            val field = firstField(root) ?: return toast(NO_FIELD)
            field.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
            field.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
        waitFor(id, SequenceRunner.FIELD_WAIT_MS, { readyFor(pkg) }) { ready ->
            if (!ready) {
                toast(NO_FIELD)
            } else {
                Log.d(TAG, "sequence: ${item.steps.size} steps")
                runner.start(item.steps)
            }
        }
    }

    /**
     * The field to start in: an input field with a user name word in its id
     * or hint, else the input field before the first password field, else
     * the first input field.
     */
    private fun firstField(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        val fields = ArrayList<AccessibilityNodeInfo>()
        fun visit(n: AccessibilityNodeInfo, depth: Int) {
            if (fields.size >= MAX_FIELDS || depth > MAX_DEPTH) return
            if (n.isEditable && n.isVisibleToUser && n.isEnabled) fields.add(n)
            for (i in 0 until n.childCount) n.getChild(i)?.let { visit(it, depth + 1) }
        }
        visit(root, 0)
        if (fields.isEmpty()) return null
        fields.firstOrNull { f ->
            if (f.isPassword) return@firstOrNull false
            val words = listOfNotNull(f.viewIdResourceName?.substringAfterLast('/'), f.hintText?.toString())
                .map { it.lowercase(Locale.ROOT) }
            words.any { w -> FormParser.userWords.any { w.contains(it) } }
        }?.let { return it }
        val pw = fields.indexOfFirst { it.isPassword }
        return if (pw > 0) fields[pw - 1] else fields[0]
    }

    /** The host of the page in the browser [pkg], when its window is in front. */
    fun browserHost(pkg: String): String? {
        val root = rootInActiveWindow ?: return null
        if (root.packageName?.toString() != pkg) return null
        return hostOf(root, pkg)
    }

    private fun hostOf(root: AccessibilityNodeInfo, pkg: String): String? {
        val id = ADDRESS_BARS[pkg] ?: return null
        val text = root.findAccessibilityNodeInfosByViewId("$pkg:id/$id")?.firstOrNull()?.text?.toString()?.trim()
        if (text.isNullOrEmpty() || text.any { it.isWhitespace() }) return null
        return AutofillIndex.hostOf(text)?.takeIf { it.contains('.') }
    }

    companion object {
        private const val TAG = "KpmAccessibility"
        private const val NO_FIELD = "No input field found."
        private const val RETURN_WAIT_MS = 5000L
        private const val FOCUS_MS = 400L
        private const val POLL_MS = 100L
        private const val MAX_FIELDS = 40
        private const val MAX_DEPTH = 60

        /** The connected service, or null when the user did not switch it on. */
        @Volatile var instance: KpmAccessibilityService? = null
            private set

        /**
         * The view id of the address bar of each browser. Only ids that were
         * checked on a device are listed. A browser without a row gets no
         * direct match: the user selects the entry in the app window.
         */
        private val ADDRESS_BARS = mapOf<String, String>()
    }
}
