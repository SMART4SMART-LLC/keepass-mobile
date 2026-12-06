package com.smart4smart.keepassmobile

import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.SystemClock
import android.provider.Settings
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo

/**
 * Auto-type: the parts that the app keyboard and the accessibility service
 * share. Both type the key sequence of an entry (KeePass auto-type) into the
 * input field of another app.
 */
object AutoType {
    /** Change back to the previous keyboard after a completed sequence. */
    const val PREF_SWITCH_BACK = "switchBack"

    /** Block screenshots of the keyboard and of the entry list. */
    const val PREF_SECURE = "secureWindow"

    fun prefs(context: Context) = context.getSharedPreferences(KpmAutofillService.PREFS, Context.MODE_PRIVATE)

    /** True when the user switched on the accessibility service of the app. */
    fun accessibilityEnabled(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        val list = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
        val me = ComponentName(context, KpmAccessibilityService::class.java)
        return list.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    /**
     * The host of the page in the browser [pkg], read from its address bar
     * by the accessibility service. Null when the service is off or the
     * address bar is not known or not on the screen.
     */
    fun browserHost(pkg: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return null
        return KpmAccessibilityService.instance?.browserHost(pkg)
    }

    /** The entries of the open database for the app [pkg] (a browser: for its page [host]). */
    fun matches(items: List<AutofillIndex.Item>, pkg: String, host: String?): List<AutofillIndex.Item> =
        if (KnownBrowsers.isBrowser(pkg)) {
            // A web login never counts for the package of its browser.
            if (host == null) emptyList() else AutofillIndex.matchDomain(items, host)
        } else {
            AutofillIndex.matchPackage(items, pkg)
        }

    const val MSG_OFF = "Auto-type is off for this entry."
    const val MSG_UNSUPPORTED = "This sequence is not supported on the phone."
}

/** One step of a compiled key sequence. */
sealed class TypeStep {
    class Text(val value: String) : TypeStep()
    class Key(val key: String) : TypeStep()

    /** Wait once. */
    class Delay(val ms: Long) : TypeStep()

    /** Wait between all following steps. */
    class Gap(val ms: Long) : TypeStep()

    companion object {
        const val TAB = "tab"
        const val ENTER = "enter"
        const val BACKSPACE = "backspace"
        const val CLEAR = "clear"

        /** A step from the map of the Dart part, or null for a kind that is not known. */
        fun of(m: Map<String, Any?>): TypeStep? = when (m["t"]) {
            "text" -> (m["v"] as? String)?.let { Text(it) }
            "key" -> (m["k"] as? String)?.takeIf { it == TAB || it == ENTER || it == BACKSPACE || it == CLEAR }
                ?.let { Key(it) }
            "delay" -> (m["ms"] as? Number)?.let { Delay(it.toLong()) }
            "gap" -> (m["ms"] as? Number)?.let { Gap(it.toLong()) }
            else -> null
        }
    }
}

/**
 * The entry that the user selected for typing, and the app that it was
 * selected for. It is kept in memory only. It ends at the lock of the
 * database, at the lock time, after [LIFETIME_MS], and when another app
 * asks for it. An entry that was selected for one app is never typed into
 * a different app.
 */
object TypeTarget {
    const val LIFETIME_MS = 5 * 60 * 1000L

    private var item: AutofillIndex.Item? = null
    private var pkg: String? = null
    private var time = 0L

    /** Called after a [set] that the accessibility service asked for, with the app of the entry. */
    @Volatile var onSet: ((String?) -> Unit)? = null

    /**
     * [packageName] is the app of the entry. Null means the first other app
     * that asks (an entry from the entry screen of this app). [notify] is
     * true when the accessibility service asked for the selection.
     */
    fun set(i: AutofillIndex.Item, packageName: String?, notify: Boolean = false) {
        synchronized(this) {
            item = i
            pkg = packageName
            time = SystemClock.elapsedRealtime()
        }
        if (notify) onSet?.invoke(packageName)
    }

    @Synchronized
    fun clear() {
        item = null
        pkg = null
        time = 0
    }

    /** The entry for the app [packageName], or null. [self] is the package of this app. */
    @Synchronized
    fun forPackage(packageName: String, self: String): AutofillIndex.Item? {
        val i = item ?: return null
        if (SystemClock.elapsedRealtime() - time > LIFETIME_MS || AutofillIndex.current() == null) {
            clear()
            return null
        }
        // This app is between the selection and the other app: nothing changes.
        if (packageName == self) return null
        if (pkg == null) pkg = packageName
        if (pkg != packageName) {
            clear()
            return null
        }
        return i
    }
}

/** The input field in focus, as the keyboard or the accessibility service reaches it. */
interface EditorConn {
    /** The properties of the field, or null when no field takes input. */
    fun info(): EditorInfo?
    fun commit(text: String): Boolean
    fun key(code: Int): Boolean
    fun action(id: Int): Boolean
    fun selectAll(): Boolean
}

/** Types text and keys into the field of an [EditorConn], as an Android keyboard does. */
class TypeOutput(private val conn: EditorConn) {
    fun ready(): Boolean = conn.info() != null

    fun text(s: String): Boolean = s.isEmpty() || conn.commit(s)

    /** The action "next" when the field asks for it, else the Tab key. */
    fun tab(): Boolean {
        val o = conn.info()?.imeOptions ?: return false
        val next = (o and EditorInfo.IME_MASK_ACTION) == EditorInfo.IME_ACTION_NEXT ||
            (o and EditorInfo.IME_FLAG_NAVIGATE_NEXT) != 0
        return if (next) conn.action(EditorInfo.IME_ACTION_NEXT) else conn.key(KeyEvent.KEYCODE_TAB)
    }

    /** The action of the field (go, done, search, send, next), else the Enter key. */
    fun enter(): Boolean {
        val o = conn.info()?.imeOptions ?: return false
        val action = o and EditorInfo.IME_MASK_ACTION
        val useAction = (o and EditorInfo.IME_FLAG_NO_ENTER_ACTION) == 0 &&
            action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED
        return if (useAction) conn.action(action) else conn.key(KeyEvent.KEYCODE_ENTER)
    }

    fun backspace(): Boolean = conn.key(KeyEvent.KEYCODE_DEL)

    /** Removes the content of the field. */
    fun clear(): Boolean = conn.selectAll() && conn.commit("")

    fun key(k: String): Boolean = when (k) {
        TypeStep.TAB -> tab()
        TypeStep.ENTER -> enter()
        TypeStep.BACKSPACE -> backspace()
        TypeStep.CLEAR -> clear()
        else -> false
    }
}

/**
 * Runs the steps of a key sequence on the main thread. After a step that
 * moves the focus (Tab, Enter) the next text or key waits until Android
 * reports a new input field ([fieldChanged]); when none comes in
 * [FIELD_WAIT_MS], the sequence stops. [onDone] gets true for a completed
 * sequence, else false and a message without any field value.
 */
class SequenceRunner(
    private val out: TypeOutput,
    private val handler: Handler,
    private val onDone: (ok: Boolean, message: String?) -> Unit,
) {
    private var steps: List<TypeStep> = emptyList()
    private var pos = 0
    private var gap = 0L
    private var awaitField = false
    private var waiting = false
    private var settleUntil = 0L

    var running = false
        private set

    private val nextStep = Runnable { next() }
    private val fieldTimeout = Runnable {
        if (running && waiting) finish(false, "The next field did not get the focus. The sequence stopped.")
    }

    fun start(list: List<TypeStep>) {
        cancel()
        steps = list
        pos = 0
        gap = 0
        awaitField = false
        waiting = false
        settleUntil = 0
        running = true
        next()
    }

    /** Android reported a new input field. */
    fun fieldChanged() {
        if (!running || !awaitField) return
        awaitField = false
        // The new field needs a moment before it takes input.
        settleUntil = SystemClock.uptimeMillis() + SETTLE_MS
        if (waiting) {
            waiting = false
            handler.removeCallbacks(fieldTimeout)
            handler.postDelayed(nextStep, SETTLE_MS)
        }
    }

    fun cancel() {
        running = false
        handler.removeCallbacks(nextStep)
        handler.removeCallbacks(fieldTimeout)
    }

    private fun finish(ok: Boolean, message: String?) {
        cancel()
        onDone(ok, message)
    }

    private fun next() {
        while (running) {
            if (pos >= steps.size) {
                finish(true, null)
                return
            }
            when (val s = steps[pos]) {
                is TypeStep.Gap -> {
                    gap = s.ms
                    pos++
                }
                is TypeStep.Delay -> {
                    pos++
                    handler.postDelayed(nextStep, s.ms)
                    return
                }
                is TypeStep.Text, is TypeStep.Key -> {
                    if (awaitField) {
                        waiting = true
                        handler.postDelayed(fieldTimeout, FIELD_WAIT_MS)
                        return
                    }
                    val settle = settleUntil - SystemClock.uptimeMillis()
                    if (settle > 0) {
                        handler.postDelayed(nextStep, settle)
                        return
                    }
                    val ok = if (s is TypeStep.Text) out.text(s.value) else out.key((s as TypeStep.Key).key)
                    if (!ok) {
                        finish(false, "The field did not take the input. The sequence stopped.")
                        return
                    }
                    if (s is TypeStep.Key && (s.key == TypeStep.TAB || s.key == TypeStep.ENTER)) awaitField = true
                    pos++
                    handler.postDelayed(nextStep, maxOf(gap, STEP_MS))
                    return
                }
            }
        }
    }

    companion object {
        const val FIELD_WAIT_MS = 2000L
        const val SETTLE_MS = 150L
        const val STEP_MS = 40L
    }
}
