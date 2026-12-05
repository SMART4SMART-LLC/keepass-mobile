package com.smart4smart.keepassmobile

import android.app.PendingIntent
import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.InlinePresentation
import android.service.autofill.SaveCallback
import android.service.autofill.SaveRequest
import android.text.InputType
import android.util.Log
import android.view.View
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import android.widget.inline.InlinePresentationSpec
import androidx.autofill.inline.v1.InlineSuggestionUi
import java.util.Locale

/** Fields of a form that the service can fill. */
class ParsedForm(
    val userName: AutofillId?,
    val password: AutofillId?,
    val webDomain: String?,
    val packageName: String,
) {
    val ids: List<AutofillId> get() = listOfNotNull(userName, password)
}

object FormParser {
    private val userWords = listOf("user", "login", "email", "e-mail", "mail", "account", "username", "benutzer")
    private val passWords = listOf("pass", "pwd", "kennwort", "passwort")

    fun parse(structure: AssistStructure): ParsedForm {
        var user: AutofillId? = null
        var pass: AutofillId? = null
        var lastText: AutofillId? = null
        var userBeforePass: AutofillId? = null
        var domain: String? = null

        fun visit(n: AssistStructure.ViewNode) {
            if (domain == null && !n.webDomain.isNullOrEmpty()) domain = n.webDomain
            val id = n.autofillId
            if (id != null && n.autofillType == View.AUTOFILL_TYPE_TEXT && n.visibility == View.VISIBLE) {
                when (kind(n)) {
                    1 -> if (user == null) user = id
                    2 -> if (pass == null) {
                        pass = id
                        userBeforePass = lastText
                    }
                    else -> {}
                }
                if (kind(n) != 2 && isTextInput(n)) lastText = id
            }
            for (i in 0 until n.childCount) visit(n.getChildAt(i))
        }

        for (i in 0 until structure.windowNodeCount) visit(structure.getWindowNodeAt(i).rootViewNode)
        if (user == null && pass != null) user = userBeforePass
        return ParsedForm(user, pass, domain, structure.activityComponent.packageName)
    }

    private fun isTextInput(n: AssistStructure.ViewNode): Boolean {
        if (n.className?.contains("EditText") == true) return true
        val tag = n.htmlInfo?.tag?.lowercase(Locale.ROOT)
        return tag == "input"
    }

    /** 1: user name, 2: password, 0: other. */
    private fun kind(n: AssistStructure.ViewNode): Int {
        n.autofillHints?.forEach { h ->
            val v = h.lowercase(Locale.ROOT)
            if (v.contains("password")) return 2
            if (v.contains("username") || v.contains("email")) return 1
        }
        val cls = n.inputType and InputType.TYPE_MASK_CLASS
        val variation = n.inputType and InputType.TYPE_MASK_VARIATION
        if (cls == InputType.TYPE_CLASS_TEXT) {
            if (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            ) return 2
            if (variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
            ) return 1
        }
        n.htmlInfo?.attributes?.forEach { a ->
            val name = a.first?.lowercase(Locale.ROOT) ?: return@forEach
            val value = a.second?.lowercase(Locale.ROOT) ?: return@forEach
            if (name == "type" && value == "password") return 2
            if (name == "type" && value == "email") return 1
            if (name == "autocomplete" && value.contains("password")) return 2
            if (name == "autocomplete" && (value.contains("username") || value.contains("email"))) return 1
            if ((name == "name" || name == "id") && passWords.any { value.contains(it) }) return 2
            if ((name == "name" || name == "id") && userWords.any { value.contains(it) }) return 1
        }
        val words = listOfNotNull(n.idEntry, n.hint, n.contentDescription?.toString()).map { it.lowercase(Locale.ROOT) }
        if (words.any { w -> passWords.any { w.contains(it) } }) return 2
        if (words.any { w -> userWords.any { w.contains(it) } }) return 1
        return 0
    }
}

/**
 * The autofill service. With a locked database it does the minimum: it
 * finds the fields and offers one item that opens the app for the unlock.
 * It starts no part of the Flutter app and reads no database file.
 */
class KpmAutofillService : AutofillService() {

    override fun onFillRequest(request: FillRequest, cancellationSignal: CancellationSignal, callback: FillCallback) {
        val structure = request.fillContexts.lastOrNull()?.structure
        if (structure == null) {
            callback.onSuccess(null)
            return
        }
        val form = FormParser.parse(structure)
        Log.d(TAG, "fill request: package=${form.packageName} domain=${form.webDomain} " +
            "user=${form.userName != null} password=${form.password != null} unlocked=${AutofillIndex.current() != null}")
        if (form.packageName == packageName || form.ids.isEmpty()) {
            callback.onSuccess(null)
            return
        }
        val inline = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) request.inlineSuggestionsRequest else null
        val specs: List<InlinePresentationSpec> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) inline?.inlinePresentationSpecs ?: emptyList() else emptyList()
        val maxInline = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) inline?.maxSuggestionCount ?: 0 else 0

        val response = FillResponse.Builder()
        val items = AutofillIndex.current()
        var count = 0
        val browser = form.webDomain != null && KnownBrowsers.isBrowser(form.packageName)
        // A web domain from an app that is not a known browser is not
        // trusted for a direct fill (no Digital Asset Links check).
        val trusted = form.webDomain == null || browser
        if (items != null && trusted) {
            val matches = if (form.webDomain != null) {
                AutofillIndex.matchDomain(items, form.webDomain)
            } else {
                AutofillIndex.matchPackage(items, form.packageName)
            }
            for (m in matches.take(8)) {
                val spec = specs.getOrNull(minOf(count, specs.size - 1))
                val ds = dataset(form, m.title, m.userName, m.userName, m.password, spec, count < maxInline - 1)
                response.addDataset(ds)
                count++
            }
        }
        // Last item: open the app (unlock, or search and select).
        val label = when {
            items == null -> "Unlock KeePass Mobile"
            !trusted -> "KeePass Mobile: check the app, then select"
            else -> "Search in KeePass Mobile"
        }
        val spec = specs.lastOrNull()
        response.addDataset(openAppDataset(form, label, spec, maxInline > 0))
        callback.onSuccess(response.build())
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        callback.onSuccess()
    }

    private fun presentation(title: String, subtitle: String): RemoteViews {
        val rv = RemoteViews(packageName, R.layout.autofill_item)
        rv.setTextViewText(R.id.autofill_title, title)
        rv.setTextViewText(R.id.autofill_subtitle, subtitle)
        return rv
    }

    private fun inlinePresentation(spec: InlinePresentationSpec?, title: String, subtitle: String, pi: PendingIntent): InlinePresentation? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || spec == null) return null
        if (!androidx.autofill.inline.UiVersions.getVersions(spec.style).contains(androidx.autofill.inline.UiVersions.INLINE_UI_VERSION_1)) {
            return null
        }
        val b = InlineSuggestionUi.newContentBuilder(pi).setTitle(title)
        if (subtitle.isNotEmpty()) b.setSubtitle(subtitle)
        return InlinePresentation(b.build().slice, spec, false)
    }

    private fun attributionIntent(): PendingIntent = PendingIntent.getActivity(
        this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    @Suppress("DEPRECATION")
    private fun dataset(
        form: ParsedForm, title: String, subtitle: String, user: String, password: String,
        spec: InlinePresentationSpec?, useInline: Boolean,
    ): Dataset {
        val p = presentation(title, subtitle)
        val b = Dataset.Builder(p)
        val ip = if (useInline) inlinePresentation(spec, title, subtitle, attributionIntent()) else null
        if (ip != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) b.setInlinePresentation(ip)
        form.userName?.let { b.setValue(it, AutofillValue.forText(user), p) }
        form.password?.let { b.setValue(it, AutofillValue.forText(password), p) }
        return b.build()
    }

    @Suppress("DEPRECATION")
    private fun openAppDataset(form: ParsedForm, label: String, spec: InlinePresentationSpec?, useInline: Boolean): Dataset {
        val intent = Intent(this, AutofillActivity::class.java).apply {
            putExtra(AutofillActivity.EXTRA_DOMAIN, form.webDomain)
            putExtra(AutofillActivity.EXTRA_PACKAGE, form.packageName)
            putExtra(AutofillActivity.EXTRA_TRUSTED, form.webDomain == null || KnownBrowsers.isBrowser(form.packageName))
            putExtra(AutofillActivity.EXTRA_USER_ID, form.userName)
            putExtra(AutofillActivity.EXTRA_PASSWORD_ID, form.password)
        }
        val flags = PendingIntent.FLAG_CANCEL_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        val pi = PendingIntent.getActivity(this, REQUEST_AUTH, intent, flags)
        val p = presentation(label, AutofillIndex.databaseName)
        val b = Dataset.Builder(p)
        val ip = if (useInline) inlinePresentation(spec, label, "", attributionIntent()) else null
        if (ip != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) b.setInlinePresentation(ip)
        for (id in form.ids) b.setValue(id, null, p)
        b.setAuthentication(pi.intentSender)
        return b.build()
    }

    companion object {
        const val REQUEST_AUTH = 7201
        const val TAG = "KpmAutofill"

        fun isEnabled(context: Context): Boolean {
            val am = context.getSystemService(android.view.autofill.AutofillManager::class.java) ?: return false
            return am.hasEnabledAutofillServices()
        }
    }
}

object KnownBrowsers {
    private val list = setOf(
        "com.android.chrome", "com.chrome.beta", "com.chrome.dev", "com.chrome.canary",
        "org.mozilla.firefox", "org.mozilla.firefox_beta", "org.mozilla.fenix", "org.mozilla.focus",
        "com.sec.android.app.sbrowser", "com.microsoft.emmx", "com.brave.browser",
        "com.duckduckgo.mobile.android", "com.opera.browser", "com.opera.mini.native",
        "com.vivaldi.browser", "com.kiwibrowser.browser", "org.chromium.chrome", "com.google.android.webview",
        "app.vanadium.browser", "org.bromite.bromite", "com.ecosia.android", "org.torproject.torbrowser",
    )

    fun isBrowser(pkg: String) = list.contains(pkg)
}
