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
        /** Auto-type state: [SEQ_OK], [SEQ_OFF] or [SEQ_UNSUPPORTED]. */
        val seq: String = SEQ_OFF,
        /** The compiled key sequence, when [seq] is [SEQ_OK]. */
        val steps: List<TypeStep> = emptyList(),
        /** The other text fields of the entry: name and value. */
        val fields: List<Pair<String, String>> = emptyList(),
    )

    const val SEQ_OK = "ok"
    const val SEQ_OFF = "off"
    const val SEQ_UNSUPPORTED = "unsupported"

    /** An item from the map that the Dart part of the app sends. */
    @Suppress("UNCHECKED_CAST")
    fun itemOf(m: Map<String, Any?>): Item {
        val raw = (m["steps"] as? List<Map<String, Any?>>) ?: emptyList()
        val steps = raw.mapNotNull { TypeStep.of(it) }
        var seq = m["seq"] as? String ?: SEQ_OFF
        // A step that this part does not know: the sequence is not run.
        if (seq == SEQ_OK && steps.size != raw.size) seq = SEQ_UNSUPPORTED
        return Item(
            uuid = m["uuid"] as? String ?: "",
            title = m["title"] as? String ?: "",
            userName = m["userName"] as? String ?: "",
            password = m["password"] as? String ?: "",
            hosts = (m["hosts"] as? List<String>) ?: emptyList(),
            packages = (m["packages"] as? List<String>) ?: emptyList(),
            seq = seq,
            steps = if (seq == SEQ_OK) steps else emptyList(),
            fields = ((m["fields"] as? List<Map<String, Any?>>) ?: emptyList()).map {
                (it["name"] as? String ?: "") to (it["value"] as? String ?: "")
            },
        )
    }

    @Volatile private var items: List<Item>? = null
    @Volatile private var deadline: Long = 0
    @Volatile private var owner: Int = 0
    @Volatile var databaseName: String = ""
        private set

    /**
     * [ownerId] names the window of the app that unlocked the database (the
     * app itself, or the window that the autofill service or auto-type
     * opens). Each window has its own lock timer.
     */
    fun set(list: List<Item>, deadlineMs: Long, name: String, ownerId: Int) {
        items = list
        deadline = deadlineMs
        databaseName = name
        owner = ownerId
    }

    fun touch(deadlineMs: Long, ownerId: Int) {
        if (items != null && owner == ownerId) deadline = deadlineMs
    }

    /**
     * A lock. [ownerId] 0 (a lock that the user started) erases the index.
     * The lock timer of the window [ownerId] erases it only when this
     * window published it: the timer of one window does not erase the index
     * of a database that the user unlocked in another window after it.
     */
    fun clear(ownerId: Int) {
        if (ownerId == 0 || owner == ownerId) clear()
    }

    private fun clear() {
        items = null
        deadline = 0
        owner = 0
        databaseName = ""
        TypeTarget.clear()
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
