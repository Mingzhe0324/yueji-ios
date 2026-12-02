package com.yueji.android.preview

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.enableEdgeToEdge
import androidx.activity.compose.setContent
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.ui.graphics.Color
import java.math.BigDecimal
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

class MainActivity : ComponentActivity() {
    companion object { val inboxRequest = kotlinx.coroutines.flow.MutableStateFlow(0L) }
    override fun onNewIntent(intent: android.content.Intent) { super.onNewIntent(intent); setIntent(intent); if (intent.getBooleanExtra("openInbox", false)) inboxRequest.value += 1 }
    override fun onStart() { super.onStart(); LedgerFeedback.foreground = true }
    override fun onStop() { LedgerFeedback.foreground = false; LedgerFeedback.stop(); super.onStop() }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (intent.getBooleanExtra("openInbox", false)) inboxRequest.value += 1
        setContent {
            YueJiTheme { AppShell(LedgerStore(applicationContext)) }
        }
    }
}
fun money(cents: Long) = "RM " + amount(cents)
fun amount(cents: Long) = BigDecimal.valueOf(cents, 2).toPlainString()
fun displayDate(date: Long): String = Instant.ofEpochMilli(date).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("yyyy年M月d日 EEEE", Locale.SIMPLIFIED_CHINESE))
fun EntryKind.label(): String = when (this) {
    EntryKind.EXPENSE -> "消费支出"; EntryKind.INCOME -> "收入"; EntryKind.TRANSFER -> "账户互转"
    EntryKind.LEND -> "借钱给对方"; EntryKind.BORROW -> "向对方借钱"; EntryKind.RECEIVE -> "收到还款"
    EntryKind.REPAY -> "还款／净结算"; EntryKind.RETURN -> "退钱给对方"; EntryKind.OFFSET -> "双方抵扣"
    EntryKind.REFUND -> "商家退款"; EntryKind.REIMBURSEMENT -> "报销到账"
}
