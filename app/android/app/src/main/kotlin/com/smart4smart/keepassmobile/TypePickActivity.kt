package com.smart4smart.keepassmobile

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import android.widget.ArrayAdapter
import android.widget.ListView

/**
 * A short list for the accessibility service: the open database has
 * several entries for the app or the web page in front. The user selects
 * one, or opens the search of the app. The list comes from the search
 * index in memory; the intent holds no entry data.
 */
class TypePickActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (AutoType.prefs(this).getBoolean(AutoType.PREF_SECURE, true)) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        val pkg = intent.getStringExtra(EXTRA_PACKAGE) ?: ""
        val host = intent.getStringExtra(EXTRA_HOST)
        val matches = AutofillIndex.current()?.let { AutoType.matches(it, pkg, host) } ?: emptyList()
        if (pkg.isEmpty() || matches.isEmpty()) {
            finish()
            return
        }
        title = "Type into ${host ?: pkg}"
        val labels = matches.map { if (it.userName.isEmpty()) it.title else "${it.title}\n${it.userName}" } +
            "Search in KeePass Mobile"
        val list = ListView(this)
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ ->
            if (position < matches.size) {
                TypeTarget.set(matches[position], pkg, notify = true)
            } else {
                startActivity(AutofillActivity.typeIntent(this, pkg, host, forService = true))
            }
            finish()
        }
        setContentView(list)
    }

    companion object {
        private const val EXTRA_PACKAGE = "kpm.package"
        private const val EXTRA_HOST = "kpm.host"

        fun intent(context: Context, pkg: String, host: String?): Intent =
            Intent(context, TypePickActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
                putExtra(EXTRA_PACKAGE, pkg)
                putExtra(EXTRA_HOST, host)
            }
    }
}
