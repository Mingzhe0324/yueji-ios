package com.yueji.android.preview

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer

enum class CashFeedback { INCOMING, OUTGOING, NEUTRAL }
fun Entry.feedbackDirection(): CashFeedback = when (kind) {
    EntryKind.INCOME, EntryKind.RECEIVE, EntryKind.BORROW, EntryKind.REIMBURSEMENT -> CashFeedback.INCOMING
    EntryKind.EXPENSE -> if (payer == null) CashFeedback.OUTGOING else CashFeedback.NEUTRAL
    EntryKind.LEND, EntryKind.REPAY, EntryKind.RETURN -> CashFeedback.OUTGOING
    EntryKind.REFUND -> if (account.isNotBlank()) CashFeedback.INCOMING else CashFeedback.NEUTRAL
    EntryKind.TRANSFER, EntryKind.OFFSET -> CashFeedback.NEUTRAL
}

/** Foreground confirmation only. Never plays merely because a preview or balance changes. */
object LedgerFeedback {
    private var player: MediaPlayer? = null
    var foreground = false
    fun stop() { player?.release(); player = null }
    fun play(context: Context, direction: CashFeedback) {
        if (!foreground || !appearancePreferences(context).getBoolean("sounds", true)) return
        val audio = context.getSystemService(AudioManager::class.java)
        val notifications = context.getSystemService(NotificationManager::class.java)
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL || notifications.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return
        stop()
        val resource = when (direction) {
            CashFeedback.INCOMING -> R.raw.yueji_incoming
            CashFeedback.OUTGOING -> R.raw.yueji_outgoing
            CashFeedback.NEUTRAL -> R.raw.yueji_reminder
        }
        // Use notification/sonification volume, never the music volume or an alarm stream.
        val next = MediaPlayer()
        try {
            next.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            context.resources.openRawResourceFd(resource).use { next.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
            player = next
            next.setVolume(.55f, .55f)
            next.setOnPreparedListener { if (foreground && player === it) it.start() else if (player === it) stop() }
            next.setOnCompletionListener { if (player === it) stop() }
            next.setOnErrorListener { media, _, _ -> if (player === media) stop(); true }
            next.prepareAsync()
        } catch (_: Exception) { next.release(); if (player === next) player = null }
    }
}
