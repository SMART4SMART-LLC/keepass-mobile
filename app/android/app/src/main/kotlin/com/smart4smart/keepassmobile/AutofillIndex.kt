package com.smart4smart.keepassmobile

import android.net.Uri
import java.util.Locale

/**
 * The search index for the autofill service. It exists only while a
 * database is unlocked: the app fills it at unlock and clears it at lock.
 * It is kept in memory only. The deadline is the lock time of the app; the
 * service does not use the index after it, also when the app process was
 * frozen and its lock timer did not run.
 */
object AutofillIndex {
    class Item(
        val uuid: String,
        val title: String,
        val userName: String,
        val password: String,
        val hosts: List<String>,
        val packages: List<String>,
    )

    @Volatile private var items: List<Item>? = null
    @Volatile private var deadline: Long = 0
    @Volatile var databaseName: String = ""
        private set

    fun set(list: List<Item>, deadlineMs: Long, name: String) {
        items = list
        deadline = deadlineMs
        databaseName = name
    }

    fun touch(deadlineMs: Long) {
        if (items != null) deadline = deadlineMs
    }

    fun clear() {
        items = null
        deadline = 0
        databaseName = ""
    }

    /** The items, or null when no database is unlocked or the lock time passed. */
    fun current(): List<Item>? {
        val l = items ?: return null
        if (deadline > 0 && System.currentTimeMillis() > deadline) {
            clear()
            return null
        }
        return l
    }

    fun hostOf(url: String): String? {
        val t = url.trim()
        if (t.isEmpty()) return null
        val u = Uri.parse(if (t.contains("://")) t else "https://$t")
        if (u.scheme == "androidapp") return null
        return u.host?.lowercase(Locale.ROOT)?.removePrefix("www.")?.takeIf { it.isNotEmpty() }
    }

    fun packageOf(url: String): String? {
        val t = url.trim()
        if (!t.startsWith("androidapp://", ignoreCase = true)) return null
        return t.substring("androidapp://".length).trim('/').lowercase(Locale.ROOT).takeIf { it.isNotEmpty() }
    }

    /** Entries for a web domain: the same host, or the domain is a subdomain of the entry host. */
    fun matchDomain(list: List<Item>, domain: String): List<Item> {
        val d = domain.lowercase(Locale.ROOT).removePrefix("www.")
        return list.filter { i -> i.hosts.any { h -> d == h || d.endsWith(".$h") } }
    }

    fun matchPackage(list: List<Item>, pkg: String): List<Item> {
        val p = pkg.lowercase(Locale.ROOT)
        return list.filter { i -> i.packages.contains(p) }
    }
}
