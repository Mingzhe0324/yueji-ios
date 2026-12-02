package com.yueji.android.preview

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build

/** Result alerts disclose neither counterparty nor notification body on the lock screen. */
object ResultNotifications {
    fun prepare(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build()
        listOf(Triple("incoming", "入账记账结果", R.raw.yueji_incoming), Triple("outgoing", "出账记账结果", R.raw.yueji_outgoing), Triple("review", "待处理提醒", R.raw.yueji_reminder)).forEach { (id, label, resource) ->
            val channel = NotificationChannel("yueji.$id.v1", label, NotificationManager.IMPORTANCE_DEFAULT)
            val resourceName = context.resources.getResourceEntryName(resource)
            channel.setSound(Uri.parse("android.resource://${context.packageName}/raw/$resourceName"), attributes)
            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            manager.createNotificationChannel(channel)
        }
    }
    fun post(context: Context, notice: Notice, entry: Entry?) {
        if (!context.getSharedPreferences("notification-sources", Context.MODE_PRIVATE).getBoolean("result-notifications", true)) return
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        prepare(context)
        val direction = entry?.feedbackDirection() ?: CashFeedback.NEUTRAL
        val channel = when(direction) { CashFeedback.INCOMING -> "incoming"; CashFeedback.OUTGOING -> "outgoing"; CashFeedback.NEUTRAL -> "review" }
        val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("openInbox", entry == null)
        val pending = PendingIntent.getActivity(context, if (entry == null) 1 else 2, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(context, "yueji.$channel.v1")
            .setSmallIcon(R.drawable.ic_yueji).setContentTitle(if (entry == null) "有一笔通知待确认" else "已自动记账")
            .setContentText(if (entry == null) "打开月记确认用途与账户" else "打开月记查看账目")
            .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).setOnlyAlertOnce(true).setContentIntent(pending).build()
        // Stable tag: reposting the same source notice never creates a second alert.
        manager.notify(notice.id, 1, notification)
    }
}
