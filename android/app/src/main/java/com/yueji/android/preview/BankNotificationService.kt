package com.yueji.android.preview

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import kotlinx.coroutines.*
import java.security.MessageDigest

class BankNotificationService : NotificationListenerService() {
    private val worker = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName) return
        val prefs = getSharedPreferences("notification-sources", MODE_PRIVATE)
        val account = prefs.getString(sbn.packageName, null) ?: return
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val title = sbn.notification.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty().take(500)
        val body = (sbn.notification.extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: sbn.notification.extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty().take(10000)
        val id = MessageDigest.getInstance("SHA-256").digest("${sbn.packageName}|${sbn.key}|${sbn.postTime}".toByteArray()).joinToString("") { "%02x".format(it) }
        worker.launch {
            try {
                var fresh = false
                val next = LedgerStore(applicationContext).change {
                    fresh = it.notices.none { old -> old.id == id }
                    it.ingest(Notice(id, sbn.packageName, title, body, minOf(sbn.postTime, System.currentTimeMillis()), account = account), prefs.getBoolean("auto-expenses", false))
                }
                // Alert delivery failures must never turn a successfully saved payment into a capture error.
                if (fresh) next.notices.firstOrNull { it.id == id && !it.ignored }?.let { saved ->
                    runCatching { ResultNotifications.post(applicationContext, saved, next.entries.find { it.id == saved.entry }) }
                }
            } catch (_: Exception) {
                // No raw bank text is logged. Surface failure at next app open.
                prefs.edit().putBoolean("capture-error", true).apply()
            }
        }
    }
    override fun onDestroy() { worker.cancel(); super.onDestroy() }
}
