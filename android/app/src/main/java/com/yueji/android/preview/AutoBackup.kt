package com.yueji.android.preview

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

/** User-selected SAF directory only. Failure never rolls back a successfully saved local ledger. */
object AutoBackup {
    private data class Request(val context: Context, val bytes: ByteArray)
    private val requests = Channel<Request>(Channel.CONFLATED)
    private val worker = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    init {
        worker.launch {
            for (first in requests) {
                delay(1000)
                var latest = first
                while (true) { latest = requests.tryReceive().getOrNull() ?: break }
                write(latest)
            }
        }
    }
    fun queue(context: Context, bytes: ByteArray) {
        if (context.getSharedPreferences("automatic-backup", 0).getBoolean("enabled", false)) requests.trySend(Request(context.applicationContext, bytes))
    }
    private fun write(request: Request) {
        val prefs = request.context.getSharedPreferences("automatic-backup", 0)
        if (!prefs.getBoolean("enabled", false)) return
        val folder = prefs.getString("folder", null) ?: return
        var created: Uri? = null
        try {
            val tree = Uri.parse(folder)
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            created = DocumentsContract.createDocument(request.context.contentResolver, parent, "application/json", "YueJi-${System.currentTimeMillis()}.json") ?: error("无法创建备份文件")
            request.context.contentResolver.openOutputStream(created, "wt")?.use { it.write(request.bytes) } ?: error("无法写入备份文件")
            prefs.edit().putLong("last-success", System.currentTimeMillis()).remove("error").apply()
        } catch (_: Exception) {
            created?.let { runCatching { DocumentsContract.deleteDocument(request.context.contentResolver, it) } }
            prefs.edit().putString("error", "自动备份未完成，请检查所选文件夹的访问权限与可用空间。本机账本已保存。").apply()
        }
    }
}
