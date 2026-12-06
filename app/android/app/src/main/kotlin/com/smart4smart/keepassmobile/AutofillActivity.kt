package com.smart4smart.keepassmobile

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.autofill.Dataset
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.RemoteViews

/**
 * Opened by the autofill service: the Flutter app in autofill mode (unlock,
 * then select an entry). The selected entry goes back to the form as the
 * result of the authentication.
 */
class AutofillActivity : MainActivity() {
    override fun getInitialRoute(): String = "/autofill"

    fun request(): Map<String, Any?> = mapOf(
        "domain" to intent.getStringExtra(EXTRA_DOMAIN),
        "package" to intent.getStringExtra(EXTRA_PACKAGE),
        "trusted" to intent.getBooleanExtra(EXTRA_TRUSTED, true),
        "mode" to if (typeMode) "type" else "fill",
    )

    /** True when the app keyboard or the accessibility service opened the window. */
    private val typeMode: Boolean get() = intent.getStringExtra(EXTRA_MODE) == MODE_TYPE

    /**
     * Type mode: the selected entry becomes the entry that the keyboard and
     * the accessibility service type into the app of the request. It is
     * kept in memory only.
     */
    fun chooseType(item: AutofillIndex.Item) {
        TypeTarget.set(item, intent.getStringExtra(EXTRA_PACKAGE), intent.getBooleanExtra(EXTRA_NOTIFY, false))
        finish()
    }

    @Suppress("DEPRECATION")
    fun choose(title: String, user: String, password: String) {
        val userId = idExtra(EXTRA_USER_ID)
        val passId = idExtra(EXTRA_PASSWORD_ID)
        val p = RemoteViews(packageName, R.layout.autofill_item)
        p.setTextViewText(R.id.autofill_title, title)
        p.setTextViewText(R.id.autofill_subtitle, user)
        val b = Dataset.Builder(p)
        userId?.let { b.setValue(it, AutofillValue.forText(user), p) }
        passId?.let { b.setValue(it, AutofillValue.forText(password), p) }
        val reply = Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, b.build())
        setResult(Activity.RESULT_OK, reply)
        finish()
    }

    fun cancel() {
        if (!typeMode) setResult(Activity.RESULT_CANCELED)
        finish()
    }

    @Suppress("DEPRECATION")
    private fun idExtra(name: String): AutofillId? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(name, AutofillId::class.java)
        } else {
            intent.getParcelableExtra(name)
        }

    companion object {
        const val EXTRA_DOMAIN = "kpm.domain"
        const val EXTRA_PACKAGE = "kpm.package"
        const val EXTRA_TRUSTED = "kpm.trusted"
        const val EXTRA_USER_ID = "kpm.userId"
        const val EXTRA_PASSWORD_ID = "kpm.passwordId"
        const val EXTRA_MODE = "kpm.mode"
        const val MODE_TYPE = "type"
        const val EXTRA_NOTIFY = "kpm.notify"

        /**
         * The selection window in type mode, for the app [pkg] (and its web
         * page [domain]). [forService] is true when the accessibility
         * service opens it and types after the selection.
         */
        fun typeIntent(context: Context, pkg: String, domain: String?, forService: Boolean = false): Intent =
            Intent(context, AutofillActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
                putExtra(EXTRA_MODE, MODE_TYPE)
                putExtra(EXTRA_NOTIFY, forService)
                putExtra(EXTRA_PACKAGE, pkg)
                putExtra(EXTRA_DOMAIN, domain)
                putExtra(EXTRA_TRUSTED, true)
            }
    }
}
