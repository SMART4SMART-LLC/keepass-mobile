package com.smart4smart.keepassmobile

import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.InputType
import android.text.TextUtils
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Locale

/**
 * The app keyboard: a plain English keyboard (letters, digits and all ASCII
 * symbols; no suggestions, no autocorrection, no learned words) with an
 * auto-type strip above the keys. In another app the strip shows the entry
 * for that app and types its login (the phone form of KeePass auto-type).
 * It reads the entries from the search index in memory. With a locked
 * database the strip shows one key that opens the app. In this app the
 * strip is not shown. The keyboard stores nothing, reads no file and starts
 * no part of the Flutter app.
 */
class KpmKeyboardService : InputMethodService() {
    private val handler = Handler(Looper.getMainLooper())
    private var root: LinearLayout? = null

    /** The app of the field in focus. */
    private var pkg = ""
    private var locked = true
    private var entry: AutofillIndex.Item? = null
    private var matches: List<AutofillIndex.Item> = emptyList()

    /** True when the index has more entries for the app than the selected one. */
    private var canChange = false
    private var showFields = false
    private var note: String? = null

    /** The key page and the shift state. */
    private var page = LETTERS
    private var shift = SHIFT_OFF
    private var shiftTapAt = 0L

    /** The Delete key is held: it repeats. */
    private var deleting = false
    private val deleteRepeat = object : Runnable {
        override fun run() {
            if (!deleting) return
            delete()
            handler.postDelayed(this, REPEAT_MS)
        }
    }

    private val conn = object : EditorConn {
        override fun info(): EditorInfo? = if (currentInputConnection == null) null else currentInputEditorInfo

        override fun commit(text: String): Boolean = currentInputConnection?.commitText(text, 1) ?: false

        override fun key(code: Int): Boolean {
            if (currentInputConnection == null) return false
            sendDownUpKeyEvents(code)
            return true
        }

        override fun action(id: Int): Boolean = currentInputConnection?.performEditorAction(id) ?: false

        override fun selectAll(): Boolean =
            currentInputConnection?.performContextMenuAction(android.R.id.selectAll) ?: false
    }
    private val out = TypeOutput(conn)
    private val runner = SequenceRunner(out, handler) { ok, message ->
        note = message
        rebuild()
        if (ok && AutoType.prefs(this).getBoolean(AutoType.PREF_SWITCH_BACK, true)) switchBack()
    }

    override fun onCreateInputView(): View {
        val v = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(BACKGROUND)
            setPadding(dp(3), dp(4), dp(3), dp(6))
        }
        root = v
        rebuild()
        return v
    }

    override fun onEvaluateFullscreenMode(): Boolean = false

    override fun onStartInput(attribute: EditorInfo?, restarting: Boolean) {
        super.onStartInput(attribute, restarting)
        runner.fieldChanged()
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val secure = AutoType.prefs(this).getBoolean(AutoType.PREF_SECURE, true)
        window?.window?.setFlags(
            if (secure) WindowManager.LayoutParams.FLAG_SECURE else 0, WindowManager.LayoutParams.FLAG_SECURE
        )
        val p = info?.packageName ?: ""
        if (p != pkg) {
            note = null
            showFields = false
        }
        pkg = p
        if (!restarting) {
            // A number, phone or date field starts on the page with the digits.
            page = when ((info?.inputType ?: 0) and InputType.TYPE_MASK_CLASS) {
                InputType.TYPE_CLASS_NUMBER, InputType.TYPE_CLASS_PHONE, InputType.TYPE_CLASS_DATETIME -> SYMBOLS
                else -> LETTERS
            }
            shift = SHIFT_OFF
        }
        resolve()
        rebuild()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        stopDelete()
        showFields = false
    }

    override fun onDestroy() {
        stopDelete()
        runner.cancel()
        super.onDestroy()
    }

    // ---- entry ----

    /** Finds the entry for the app in focus: the selected one, else the single match of the index. */
    private fun resolve() {
        val items = AutofillIndex.current()
        locked = items == null
        matches = emptyList()
        canChange = false
        entry = if (items == null) null else TypeTarget.forPackage(pkg, packageName)
        if (items == null || pkg.isEmpty() || pkg == packageName) return
        val m = AutoType.matches(items, pkg, AutoType.browserHost(pkg))
        when {
            entry != null -> canChange = m.size > 1
            m.size == 1 -> select(m[0])
            else -> matches = m
        }
    }

    /** Drops the selected entry and shows the entries of the index for the app again. */
    private fun change() {
        if (runner.running) return
        TypeTarget.clear()
        note = null
        showFields = false
        resolve()
        rebuild()
    }

    private fun select(item: AutofillIndex.Item) {
        TypeTarget.set(item, pkg)
        canChange = matches.size > 1
        entry = item
        matches = emptyList()
    }

    /**
     * False when the entry on the keys is not valid any more (the database
     * was locked, or the entry ended, while the keyboard stayed open). The
     * keys then show the new state and nothing is typed.
     */
    private fun entryValid(): Boolean {
        val e = entry
        if (e != null && AutofillIndex.current() != null && TypeTarget.forPackage(pkg, packageName) === e) return true
        resolve()
        // The same entry again (the single entry of the index for the app,
        // after its 5 minutes ended): the key works.
        if (e != null && entry === e) return true
        showFields = false
        note = null
        rebuild()
        return false
    }

    /** Types a value of the entry. */
    private fun typeText(value: String) {
        if (runner.running || !entryValid()) return
        note = if (out.text(value)) null else NO_FIELD
        rebuild()
    }

    private fun login() {
        if (runner.running || !entryValid()) return
        val e = entry ?: return
        showFields = false
        when {
            e.seq == AutofillIndex.SEQ_OFF -> note = AutoType.MSG_OFF
            e.seq != AutofillIndex.SEQ_OK -> note = AutoType.MSG_UNSUPPORTED
            !out.ready() -> note = NO_FIELD
            else -> {
                note = null
                Log.d(TAG, "sequence for $pkg: ${e.steps.size} steps")
                runner.start(e.steps)
            }
        }
        rebuild()
    }

    /** Opens the app window: unlock, then search and select the entry for the app in focus. */
    private fun openSelection() {
        try {
            startActivity(AutofillActivity.typeIntent(this, pkg, AutoType.browserHost(pkg)))
        } catch (e: Exception) {
            Log.w(TAG, "selection window: $e")
            note = "The app could not be opened."
            rebuild()
        }
    }

    private fun switchBack() {
        val imm = getSystemService(InputMethodManager::class.java) ?: return
        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            switchToPreviousInputMethod()
        } else {
            val token = window?.window?.attributes?.token
            @Suppress("DEPRECATION")
            token != null && imm.switchToLastInputMethod(token)
        }
        if (!ok) imm.showInputMethodPicker()
    }

    // ---- typing ----

    /** Shows [message] (null: no message); the view is built again only when it changes. */
    private fun setNote(message: String?, force: Boolean = false) {
        if (message == note && !force) return
        note = message
        rebuild()
    }

    private fun typeChar(c: String) {
        if (runner.running) return
        val s = if (page == LETTERS && shift != SHIFT_OFF) c.uppercase(Locale.ROOT) else c
        val ok = out.text(s)
        val shiftEnds = shift == SHIFT_ONCE
        if (shiftEnds) shift = SHIFT_OFF
        setNote(if (ok) null else NO_FIELD, force = shiftEnds)
    }

    private fun typeKey(key: String) {
        if (runner.running) return
        setNote(if (out.key(key)) null else NO_FIELD)
    }

    private fun delete() {
        if (runner.running) return
        setNote(if (out.backspace()) null else NO_FIELD)
    }

    private fun stopDelete() {
        deleting = false
        handler.removeCallbacks(deleteRepeat)
    }

    /** One tap: the next letter is a capital. Two quick taps: all capitals. A tap after that: off. */
    private fun onShift() {
        val now = SystemClock.uptimeMillis()
        shift = when {
            shift == SHIFT_LOCK -> SHIFT_OFF
            shift == SHIFT_ONCE && now - shiftTapAt < DOUBLE_TAP_MS -> SHIFT_LOCK
            shift == SHIFT_ONCE -> SHIFT_OFF
            else -> SHIFT_ONCE
        }
        shiftTapAt = now
        rebuild()
    }

    private fun setPage(p: Int) {
        page = p
        shift = SHIFT_OFF
        rebuild()
    }

    /** The label of the Enter key: the action of the field. */
    private fun enterLabel(): String {
        val o = currentInputEditorInfo?.imeOptions ?: return "Enter"
        if ((o and EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0) return "Enter"
        return when (o and EditorInfo.IME_MASK_ACTION) {
            EditorInfo.IME_ACTION_GO -> "Go"
            EditorInfo.IME_ACTION_NEXT -> "Next"
            EditorInfo.IME_ACTION_DONE -> "Done"
            EditorInfo.IME_ACTION_SEARCH -> "Search"
            EditorInfo.IME_ACTION_SEND -> "Send"
            EditorInfo.IME_ACTION_PREVIOUS -> "Back"
            else -> "Enter"
        }
    }

    // ---- view ----

    private fun dp(v: Int): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()

    private fun keyBackground(color: Int, pressed: Int) = StateListDrawable().apply {
        fun shape(c: Int) = GradientDrawable().apply {
            cornerRadius = dp(5).toFloat()
            setColor(c)
        }
        addState(intArrayOf(android.R.attr.state_pressed), shape(pressed))
        addState(intArrayOf(), shape(color))
    }

    private fun styleBackground(style: Int) = when (style) {
        PRIMARY -> keyBackground(BLUE, BLUE_PRESSED)
        FUNCTION -> keyBackground(FUNCTION_KEY, FUNCTION_PRESSED)
        ACTIVE -> keyBackground(ACTIVE_KEY, FUNCTION_PRESSED)
        else -> keyBackground(KEY, KEY_PRESSED)
    }

    private fun tap(view: View, onTap: () -> Unit) {
        view.setOnClickListener {
            it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onTap()
        }
    }

    /** A key with a text label. */
    private fun key(
        label: String,
        style: Int = NORMAL,
        enabled: Boolean = true,
        size: Float = 15f,
        onTap: () -> Unit,
    ): TextView = TextView(this).apply {
        text = label
        gravity = Gravity.CENTER
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(if (!enabled) DISABLED_TEXT else if (style == PRIMARY) Color.WHITE else TEXT)
        setPadding(dp(4), 0, dp(4), 0)
        background = styleBackground(if (enabled) style else NORMAL)
        isEnabled = enabled
        if (enabled) tap(this, onTap)
    }

    /** A key with a drawn symbol. */
    private fun iconKey(icon: Int, style: Int, onTap: (() -> Unit)?): ImageView = ImageView(this).apply {
        setImageDrawable(KeyIcon(icon, resources.displayMetrics.density, if (style == PRIMARY) Color.WHITE else TEXT))
        scaleType = ImageView.ScaleType.CENTER
        background = styleBackground(style)
        if (onTap != null) tap(this, onTap)
    }

    /** One row of keys; each pair is a view (null: empty space) and its width weight. */
    private fun keyRow(height: Int, vararg keys: Pair<View?, Float>): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        for ((k, w) in keys) {
            val lp = LinearLayout.LayoutParams(0, height, w).apply { setMargins(dp(3), dp(3), dp(3), dp(3)) }
            addView(k ?: View(this@KpmKeyboardService), lp)
        }
    }

    private fun line(text: String, color: Int, bold: Boolean = false): TextView = TextView(this).apply {
        this.text = text
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
        setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
        setPadding(dp(6), dp(3), dp(6), dp(3))
    }

    /** A line of the strip: [main] fills it, [side] is a small key at the end. */
    private fun stripLine(main: View, side: View?): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        addView(main, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        if (side != null) {
            addView(
                side,
                LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34)).apply {
                    setMargins(dp(3), dp(2), dp(3), dp(2))
                },
            )
        }
    }

    private fun rebuild() {
        val v = root ?: return
        // A held Delete key that is removed gets no "up" any more.
        stopDelete()
        v.removeAllViews()
        // In this app (the search of the selection window, the master
        // password) the keyboard is a plain keyboard.
        if (pkg != packageName) addStrip(v)
        val e = entry
        if (showFields && e != null && pkg != packageName) addFields(v, e) else addKeys(v)
    }

    /** The auto-type strip: the entry for the app in focus and its keys. */
    private fun addStrip(v: LinearLayout) {
        val e = entry
        if (locked) {
            v.addView(
                stripLine(
                    line("KeePass Mobile: the database is locked.", TEXT),
                    key("Unlock", style = PRIMARY, size = 14f) { openSelection() },
                )
            )
            note?.let { v.addView(line(it, WARN)) }
            return
        }
        when {
            e != null -> {
                val title = line(if (e.userName.isEmpty()) e.title else "${e.title}  -  ${e.userName}", TEXT, bold = true)
                // Several entries match the app: the user can select another one.
                v.addView(stripLine(title, if (canChange) key("Change", size = 14f) { change() } else null))
            }
            matches.isNotEmpty() -> {
                val list = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
                list.addView(line("Select:", TEXT))
                for (m in matches.take(MAX_MATCHES)) {
                    val label = if (m.userName.isEmpty()) m.title else "${m.title} (${m.userName})"
                    list.addView(
                        key(label, size = 14f) {
                            select(m)
                            note = null
                            rebuild()
                        },
                        LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34)).apply {
                            setMargins(dp(3), dp(2), dp(3), dp(2))
                        },
                    )
                }
                v.addView(HorizontalScrollView(this).apply {
                    isHorizontalScrollBarEnabled = false
                    addView(list)
                })
            }
            else -> v.addView(line("No entry for this app. Tap \"Select\".", TEXT))
        }
        note?.let { v.addView(line(it, WARN)) }
        val has = e != null
        v.addView(
            keyRow(
                dp(38),
                key("Login", style = PRIMARY, enabled = has, size = 14f) { login() } to 1f,
                key("User", enabled = has && e!!.userName.isNotEmpty(), size = 14f) { typeText(e!!.userName) } to 1f,
                key("Password", enabled = has && e!!.password.isNotEmpty(), size = 14f) { typeText(e!!.password) } to 1.2f,
                key("Fields", enabled = has && e!!.fields.isNotEmpty(), size = 14f) {
                    if (entryValid()) {
                        showFields = true
                        rebuild()
                    }
                } to 1f,
                key("Select", style = FUNCTION, size = 14f) { openSelection() } to 1f,
            )
        )
    }

    /** The other fields of the entry, in place of the letter keys. */
    private fun addFields(v: LinearLayout, e: AutofillIndex.Item) {
        val h = keyHeight()
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        for ((name, value) in e.fields) {
            list.addView(keyRow(h, key(name) {
                showFields = false
                typeText(value)
            } to 1f))
        }
        // As high as three rows of keys; the fourth row is the Close key.
        v.addView(
            ScrollView(this).apply { addView(list) },
            LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (h + dp(6)) * 3),
        )
        v.addView(keyRow(h, key("Close", style = FUNCTION) {
            showFields = false
            rebuild()
        } to 1f))
    }

    private fun keyHeight(): Int =
        dp(if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) 36 else 44)

    /** One key for each character of [s]. */
    private fun chars(s: String): Array<Pair<View, Float>> {
        val upper = page == LETTERS && shift != SHIFT_OFF
        return s.map { c ->
            val label = if (upper) c.uppercaseChar().toString() else c.toString()
            val k: View = key(label, size = 20f) { typeChar(c.toString()) }
            k to 1f
        }.toTypedArray()
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun deleteKey(): ImageView = iconKey(KeyIcon.DELETE, FUNCTION, null).apply {
        contentDescription = "Delete"
        // A touch is handled below; a click comes only from a screen reader.
        setOnClickListener { delete() }
        setOnTouchListener { view, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    view.isPressed = true
                    view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    // The repeat starts first: when delete() builds the view
                    // again, this key is gone and the rebuild stops the repeat.
                    deleting = true
                    handler.postDelayed(deleteRepeat, REPEAT_START_MS)
                    delete()
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    view.isPressed = false
                    stopDelete()
                }
            }
            true
        }
    }

    private fun addKeys(v: LinearLayout) {
        val h = keyHeight()
        when (page) {
            LETTERS -> {
                v.addView(keyRow(h, *chars("qwertyuiop")))
                v.addView(keyRow(h, null to 0.5f, *chars("asdfghjkl"), null to 0.5f))
                val shiftKey = iconKey(
                    if (shift == SHIFT_LOCK) KeyIcon.SHIFT_LOCK else KeyIcon.SHIFT,
                    if (shift == SHIFT_OFF) FUNCTION else ACTIVE,
                ) { onShift() }.apply {
                    contentDescription = when (shift) {
                        SHIFT_LOCK -> "Shift, all capitals"
                        SHIFT_ONCE -> "Shift, on"
                        else -> "Shift"
                    }
                }
                v.addView(keyRow(h, shiftKey to 1.5f, *chars("zxcvbnm"), deleteKey() to 1.5f))
            }
            SYMBOLS -> {
                v.addView(keyRow(h, *chars("1234567890")))
                v.addView(keyRow(h, *chars("@#\$_&-+()/")))
                v.addView(
                    keyRow(
                        h,
                        key("=\\<", style = FUNCTION) { setPage(SYMBOLS_2) } to 1.5f,
                        *chars("*\"':;!?"),
                        deleteKey() to 1.5f,
                    )
                )
            }
            else -> {
                v.addView(keyRow(h, *chars("1234567890")))
                v.addView(keyRow(h, *chars("~`|\\^%{}[]")))
                v.addView(
                    keyRow(
                        h,
                        key("?123", style = FUNCTION) { setPage(SYMBOLS) } to 1.5f,
                        *chars("=<>+-*/"),
                        deleteKey() to 1.5f,
                    )
                )
            }
        }
        val pageKey = if (page == LETTERS) {
            key("?123", style = FUNCTION) { setPage(SYMBOLS) }
        } else {
            key("ABC", style = FUNCTION) { setPage(LETTERS) }
        }
        val other = iconKey(KeyIcon.GLOBE, FUNCTION) { switchBack() }.apply { contentDescription = "Other keyboard" }
        v.addView(
            keyRow(
                h,
                pageKey to 1.5f,
                other to 1f,
                key(",", size = 20f) { typeChar(",") } to 1f,
                key("space", size = 14f) { typeChar(" ") } to 4f,
                key(".", size = 20f) { typeChar(".") } to 1f,
                key(enterLabel(), style = PRIMARY, size = 14f) { typeKey(TypeStep.ENTER) } to 1.5f,
            )
        )
    }

    companion object {
        private const val TAG = "KpmKeyboard"
        private const val NO_FIELD = "No input field takes the text."
        private const val MAX_MATCHES = 12

        private const val LETTERS = 0
        private const val SYMBOLS = 1
        private const val SYMBOLS_2 = 2

        private const val SHIFT_OFF = 0
        private const val SHIFT_ONCE = 1
        private const val SHIFT_LOCK = 2
        private const val DOUBLE_TAP_MS = 400L

        private const val REPEAT_START_MS = 400L
        private const val REPEAT_MS = 50L

        private const val NORMAL = 0
        private const val PRIMARY = 1
        private const val FUNCTION = 2
        private const val ACTIVE = 3

        private val BACKGROUND = Color.rgb(0xE9, 0xEC, 0xF0)
        private val KEY = Color.WHITE
        private val KEY_PRESSED = Color.rgb(0xC8, 0xCD, 0xD4)
        private val FUNCTION_KEY = Color.rgb(0xD3, 0xD8, 0xDF)
        private val FUNCTION_PRESSED = Color.rgb(0xB4, 0xBB, 0xC4)
        private val ACTIVE_KEY = Color.rgb(0xB9, 0xCD, 0xE8)
        private val BLUE = Color.rgb(0x2A, 0x5A, 0x9C)
        private val BLUE_PRESSED = Color.rgb(0x1E, 0x44, 0x78)
        private val TEXT = Color.rgb(0x1E, 0x1E, 0x1E)
        private val DISABLED_TEXT = Color.rgb(0xA8, 0xAC, 0xB2)
        private val WARN = Color.rgb(0xB3, 0x4A, 0x00)

        private fun id(context: Context): String =
            ComponentName(context, KpmKeyboardService::class.java).flattenToShortString()

        /** True when the user switched on the app keyboard in the Android settings. */
        fun isEnabled(context: Context): Boolean {
            val imm = context.getSystemService(InputMethodManager::class.java) ?: return false
            return imm.enabledInputMethodList.any { it.id == id(context) }
        }

        /** True when the app keyboard is the keyboard in use. */
        fun isSelected(context: Context): Boolean =
            Settings.Secure.getString(context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD) == id(context)
    }
}

/** The symbols of the keys Shift, Delete and Other keyboard, drawn in a 24 x 24 box. */
private class KeyIcon(private val kind: Int, private val density: Float, color: Int) : Drawable() {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.STROKE
        strokeWidth = 1.8f * density
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
    }

    override fun getIntrinsicWidth() = (SIZE * density).toInt()
    override fun getIntrinsicHeight() = (SIZE * density).toInt()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val s = minOf(b.width(), b.height()) / SIZE
        canvas.save()
        canvas.translate(b.exactCenterX() - SIZE * s / 2, b.exactCenterY() - SIZE * s / 2)
        canvas.scale(s, s)
        paint.strokeWidth = 1.8f * density / s
        when (kind) {
            SHIFT, SHIFT_LOCK -> {
                val p = Path().apply {
                    moveTo(12f, 4f)
                    lineTo(4f, 12f)
                    lineTo(8.5f, 12f)
                    lineTo(8.5f, 19f)
                    lineTo(15.5f, 19f)
                    lineTo(15.5f, 12f)
                    lineTo(20f, 12f)
                    close()
                }
                paint.style = if (kind == SHIFT_LOCK) Paint.Style.FILL_AND_STROKE else Paint.Style.STROKE
                canvas.drawPath(p, paint)
                paint.style = Paint.Style.STROKE
            }
            DELETE -> {
                val p = Path().apply {
                    moveTo(8f, 5f)
                    lineTo(21f, 5f)
                    lineTo(21f, 19f)
                    lineTo(8f, 19f)
                    lineTo(2f, 12f)
                    close()
                }
                canvas.drawPath(p, paint)
                canvas.drawLine(11.5f, 9f, 17.5f, 15f, paint)
                canvas.drawLine(17.5f, 9f, 11.5f, 15f, paint)
            }
            GLOBE -> {
                canvas.drawCircle(12f, 12f, 9f, paint)
                canvas.drawOval(RectF(8f, 3f, 16f, 21f), paint)
                canvas.drawLine(3f, 12f, 21f, 12f, paint)
                canvas.drawLine(4.5f, 7.5f, 19.5f, 7.5f, paint)
                canvas.drawLine(4.5f, 16.5f, 19.5f, 16.5f, paint)
            }
        }
        canvas.restore()
    }

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity() = PixelFormat.TRANSLUCENT

    companion object {
        const val SHIFT = 0
        const val SHIFT_LOCK = 1
        const val DELETE = 2
        const val GLOBE = 3
        private const val SIZE = 24f
    }
}
