package com.yueji.android.preview

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Preview-only schema. Never imports into, or overwrites, an iOS cloud ledger. */
class LedgerStore(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "android-preview-ledger.json"))
    @Synchronized fun read(): Ledger {
        val data = try { file.openRead().use { it.readBytes() } } catch (e: java.io.FileNotFoundException) { return Ledger() }
        require(data.size <= 20_000_000) { "账本文件过大" }
        return decode(data.toString(Charsets.UTF_8))
    }
    @Synchronized fun write(ledger: Ledger) {
        val bytes = encode(ledger.checked()).toByteArray(Charsets.UTF_8)
        val stream = file.startWrite()
        try { stream.write(bytes); file.finishWrite(stream) } catch (e: Exception) { file.failWrite(stream); throw e }
    }
    companion object {
        fun encode(ledger: Ledger): String = JSONObject().apply {
            put("format", "yueji-android-preview-1")
            put("accounts", JSONArray().apply { ledger.accounts.forEach { put(JSONObject().apply {
                put("id", it.id); put("name", it.name); put("opening", it.opening)
            }) } })
            put("entries", JSONArray().apply { ledger.entries.forEach { put(JSONObject().apply {
                put("id", it.id); put("kind", it.kind.name); put("name", it.name); put("cents", it.cents)
                put("account", it.account); put("destination", it.destination ?: JSONObject.NULL)
                put("date", it.date); put("outsideBudget", it.outsideBudget)
            }) } })
        }.toString(2)
        fun decode(text: String): Ledger {
            val json = JSONObject(text)
            require(json.getString("format") == "yueji-android-preview-1") { "仅支持 Android 预览版备份，iPhone 迁移尚未开放" }
            val accounts = json.getJSONArray("accounts")
            val entries = json.getJSONArray("entries")
            return Ledger(
                (0 until accounts.length()).map { accounts.getJSONObject(it).let { a -> Account(a.getString("id"), a.getString("name"), a.getLong("opening")) } },
                (0 until entries.length()).map { entries.getJSONObject(it).let { e -> Entry(
                    e.getString("id"), EntryKind.valueOf(e.getString("kind")), e.getString("name"), e.getLong("cents"),
                    e.getString("account"), if (e.isNull("destination")) null else e.getString("destination"), e.getLong("date"), e.getBoolean("outsideBudget")
                ) } }
            ).checked()
        }
    }
}
