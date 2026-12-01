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
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val colors = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xFF89D5BD), background = Color(0xFF101916), surface = Color(0xFF18231F), secondaryContainer = Color(0xFF264D40))
                else lightColorScheme(primary = Color(0xFF136653), background = Color(0xFFF7FAF8), surface = Color(0xFFF7FAF8), surfaceVariant = Color(0xFFE3ECE6), secondaryContainer = Color(0xFFD2EBE2))
            MaterialTheme(colorScheme = colors) { AppShell(LedgerStore(applicationContext)) }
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
