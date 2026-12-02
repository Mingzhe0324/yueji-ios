package com.yueji.android.preview

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Preview-only schema. Never imports into, or overwrites, an iOS cloud ledger. */
class LedgerStore(context: Context) {
    private val appContext = context.applicationContext
    private val file = AtomicFile(File(context.filesDir, "android-preview-ledger.json"))
    fun read(): Ledger = synchronized(lock) {
        val data = try { file.openRead().use { readBounded(it) } } catch (e: java.io.FileNotFoundException) { if (file.baseFile.exists()) throw e else return@synchronized Ledger() }
        require(data.size <= 20_000_000) { "账本文件过大" }
        decode(data.toString(Charsets.UTF_8))
    }
    private fun write(ledger: Ledger) = synchronized(lock) {
        val bytes = encode(ledger.checked()).toByteArray(Charsets.UTF_8)
        require(bytes.size <= 20_000_000) { "账本超过本地文件容量，未覆盖原账本" }
        val stream = file.startWrite()
        try { stream.write(bytes); file.finishWrite(stream) } catch (e: Exception) { file.failWrite(stream); throw e }
        changes.value += 1
        AutoBackup.queue(appContext, bytes)
    }
    fun change(transform: (Ledger) -> Ledger): Ledger = synchronized(lock) {
        val previous = read()
        val next = transform(previous).checked()
        // Filtered advertising and replayed notices must not trigger writes, UI updates or backups.
        if (next != previous) write(next)
        next
    }
    fun replace(ledger: Ledger): Ledger = synchronized(lock) {
        ledger.checked()
        // Preserve even a damaged original before a confirmed restore.
        val oldBytes = if (file.baseFile.exists()) file.openRead().use { readBounded(it) } else encode(Ledger()).toByteArray(Charsets.UTF_8)
        val recovery = AtomicFile(File(file.baseFile.parentFile, "before-restore.json"))
        val out = recovery.startWrite()
        try { out.write(oldBytes); recovery.finishWrite(out) } catch (e: Exception) { recovery.failWrite(out); throw e }
        write(ledger); ledger
    }
    companion object {
        private val lock = Any()
        val changes = kotlinx.coroutines.flow.MutableStateFlow(0L)
        fun readBounded(input: java.io.InputStream): ByteArray {
            val out = java.io.ByteArrayOutputStream(); val buffer = ByteArray(8192)
            while (true) { val count = input.read(buffer); if (count < 0) break; require(out.size() + count <= 20_000_000) { "备份文件过大" }; out.write(buffer, 0, count) }
            return out.toByteArray()
        }
        fun encode(ledger: Ledger): String = JSONObject().apply {
            put("format", "yueji-android-preview-4")
            put("budget", ledger.budget)
            put("monthBudgets", JSONObject(ledger.monthBudgets))
            put("categoryBudgets", JSONObject().apply { ledger.categoryBudgets.forEach { (month, limits) -> put(month, JSONObject(limits)) } })
            put("recurring", JSONArray().apply { ledger.recurring.forEach { r -> put(JSONObject().put("id", r.id).put("name", r.name).put("cents", r.cents).put("account", r.account).put("kind", r.kind.name).put("start", r.start).put("every", r.every.name).put("enabled", r.enabled)) } })
            put("goals", JSONArray().apply { ledger.goals.forEach { g -> put(JSONObject().put("id", g.id).put("name", g.name).put("target", g.target).put("account", g.account)) } })
            put("people", JSONArray().apply { ledger.people.forEach { put(JSONObject().put("id", it.id).put("name", it.name)) } })
            put("claims", JSONArray().apply { ledger.claims.forEach { put(JSONObject().put("expense", it.expense).put("recipient", it.recipient).put("cents", it.cents)) } })
            put("notices", JSONArray().apply { ledger.notices.forEach { n -> put(JSONObject().apply {
                put("id", n.id); put("source", n.source); put("title", n.title); put("body", n.body); put("date", n.date)
                put("cents", n.cents ?: JSONObject.NULL); put("kind", n.kind?.name ?: JSONObject.NULL); put("account", n.account ?: JSONObject.NULL)
                put("entry", n.entry ?: JSONObject.NULL); put("ignored", n.ignored); put("duplicate", n.duplicate)
            }) } })
            put("accounts", JSONArray().apply { ledger.accounts.forEach { put(JSONObject().apply {
                put("id", it.id); put("name", it.name); put("opening", it.opening)
            }) } })
            put("entries", JSONArray().apply { ledger.entries.forEach { put(JSONObject().apply {
                put("id", it.id); put("kind", it.kind.name); put("name", it.name); put("cents", it.cents)
                put("account", it.account); put("destination", it.destination ?: JSONObject.NULL)
                put("date", it.date); put("outsideBudget", it.outsideBudget)
                put("category", it.category); put("shares", JSONObject(it.shares)); put("payer", it.payer ?: JSONObject.NULL)
                put("person", it.person ?: JSONObject.NULL); put("related", it.related ?: JSONObject.NULL)
                put("applications", JSONObject(it.applications)); put("notice", it.notice ?: JSONObject.NULL)
                put("rounding", it.rounding)
                put("otherNotices", JSONArray(it.otherNotices))
                put("place", it.place)
                put("budgetAllocation", it.budgetAllocation); put("occurrence", it.occurrence ?: JSONObject.NULL)
                put("items", JSONArray().apply { it.items.forEach { item -> put(JSONObject().put("id", item.id).put("name", item.name).put("cents", item.cents).put("category", item.category)) } })
            }) } })
        }.toString(2)
        fun decode(text: String): Ledger {
            val json = JSONObject(text)
            require(text.length <= 20_000_000)
            require(json.getString("format") in listOf("yueji-android-preview-1", "yueji-android-preview-2", "yueji-android-preview-3", "yueji-android-preview-4")) { "此文件不是支持的 Android 备份；iPhone 备份不能直接覆盖" }
            val accounts = json.getJSONArray("accounts")
            val entries = json.getJSONArray("entries")
            return Ledger(
                (0 until accounts.length()).map { accounts.getJSONObject(it).let { a -> Account(a.getString("id"), a.getString("name"), a.exactLong("opening")) } },
                (0 until entries.length()).map { entries.getJSONObject(it).let { e -> Entry(
                    e.getString("id"), EntryKind.valueOf(e.getString("kind")), e.getString("name"), e.exactLong("cents"),
                    e.getString("account"), e.nullString("destination"), e.exactLong("date"), e.getBoolean("outsideBudget"),
                    e.optString("category", "其他"), e.longMap("shares"), e.nullString("payer"), e.nullString("person"), e.nullString("related"), e.longMap("applications"), e.nullString("notice"), if (e.has("rounding")) e.exactLong("rounding") else 0,
                    if (e.has("otherNotices")) e.getJSONArray("otherNotices").let { a -> (0 until a.length()).map { a.getString(it) } } else emptyList(),
                    e.objects("items").map { item -> PurchaseItem(item.getString("id"), item.getString("name"), item.exactLong("cents"), item.getString("category")) }, e.optString("place", ""),
                    if (e.has("budgetAllocation")) e.exactLong("budgetAllocation") else 0, e.nullString("occurrence")
                ) } },
                json.objects("people").map { Person(it.getString("id"), it.getString("name")) },
                json.objects("claims").map { Claim(it.getString("expense"), it.getString("recipient"), it.exactLong("cents")) },
                if (json.has("budget")) json.exactLong("budget") else 0,
                json.objects("notices").map { n -> Notice(n.getString("id"), n.getString("source"), n.getString("title"), n.getString("body"), n.exactLong("date"),
                    if (n.isNull("cents")) null else n.exactLong("cents"), n.nullString("kind")?.let { EntryKind.valueOf(it) }, n.nullString("account"), n.nullString("entry"), n.getBoolean("ignored"), n.getBoolean("duplicate")) },
                json.objects("recurring").map { r -> Recurring(r.getString("id"), r.getString("name"), r.exactLong("cents"), r.getString("account"), EntryKind.valueOf(r.getString("kind")), r.getString("start"), RepeatEvery.valueOf(r.getString("every")), r.getBoolean("enabled")) },
                json.objects("goals").map { g -> SavingGoal(g.getString("id"), g.getString("name"), g.exactLong("target"), g.getString("account")) },
                json.longMap("monthBudgets"),
                if (json.has("categoryBudgets")) json.getJSONObject("categoryBudgets").let { obj -> obj.keys().asSequence().associateWith { obj.longMap(it) } } else emptyMap()
            ).checked()
        }
        private fun JSONObject.exactLong(key: String): Long { val value = get(key); require(value is Number && value.toString().matches(Regex("-?[0-9]+"))) { "金额或日期必须是整数" }; return value.toString().toLong() }
        private fun JSONObject.nullString(key: String): String? = if (!has(key) || isNull(key)) null else getString(key)
        private fun JSONObject.longMap(key: String): Map<String, Long> { if (!has(key)) return emptyMap(); val obj = getJSONObject(key); return obj.keys().asSequence().associateWith { obj.exactLong(it) } }
        private fun JSONObject.objects(key: String): List<JSONObject> { if (!has(key)) return emptyList(); val array = getJSONArray(key); return (0 until array.length()).map { array.getJSONObject(it) } }
    }
}
