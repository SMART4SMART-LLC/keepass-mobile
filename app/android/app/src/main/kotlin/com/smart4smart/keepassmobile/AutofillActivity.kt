package com.smart4smart.keepassmobile

import android.app.Activity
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
    )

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
        setResult(Activity.RESULT_CANCELED)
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
    }
}
