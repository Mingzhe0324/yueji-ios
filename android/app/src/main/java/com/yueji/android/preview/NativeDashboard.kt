package com.yueji.android.preview

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.YearMonth

@Composable fun motionMillis(normal: Int): Int = if (LocalAppearance.current.animations && android.animation.ValueAnimator.areAnimatorsEnabled()) normal else 0

@Composable fun NativeDashboard(data: Ledger, reports: () -> Unit, inbox: () -> Unit, plans: () -> Unit, togglePrivacy: () -> Unit) {
    val hidden = LocalAppearance.current.hiddenAmounts
    val month = YearMonth.now()
    fun shown(cents: Long) = if (hidden) "••••" else money(cents)
    Card(shape = RoundedCornerShape(32.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer), modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("总余额", style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(top = 12.dp))
                TextButton(onClick = togglePrivacy) { Text(if (hidden) "显示金额" else "隐藏金额") }
            }
            // Privacy changes replace immediately; never leave the old amount in a fading layer.
            if (hidden) Text("••••", style = MaterialTheme.typography.displaySmall)
            else Crossfade(data.accounts.sumOf { data.balance(it.id) }, animationSpec = tween(motionMillis(180)), label = "balance") {
                Text(money(it), style = MaterialTheme.typography.displaySmall)
            }
            HorizontalDivider(color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = .12f))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Column(Modifier.weight(1f)) { Text("本月收入", style = MaterialTheme.typography.labelMedium); Text(shown(data.monthly(EntryKind.INCOME,month)), style = MaterialTheme.typography.titleMedium) }
                Column(Modifier.weight(1f)) { Text("个人支出", style = MaterialTheme.typography.labelMedium); Text(shown(data.monthly(EntryKind.EXPENSE,month)), style = MaterialTheme.typography.titleMedium) }
            }
        }
    }
    val budget = data.effectiveBudget(month)
    if (budget > 0) {
        val spent = data.monthly(EntryKind.EXPENSE, month, true)
        val target = (spent.toDouble() / budget).toFloat().coerceIn(0f,1f)
        // Initialize at the true value, animate subsequent updates only.
        val progress by animateFloatAsState(target, tween(motionMillis(350)), label = "budget")
        Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)) {
            Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (spent > budget) "预算已超出" else "本月预算", style = MaterialTheme.typography.titleMedium)
                Text(if (hidden) "••••" else "${if (spent > budget) "超出" else "剩余"} ${money(kotlin.math.abs(budget-spent))}")
                if (!hidden) LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth(), color = if (spent > budget) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary)
            }
        }
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilledTonalButton(onClick = reports, modifier = Modifier.weight(1f)) { Text("收支统计") }
        FilledTonalButton(onClick = plans, modifier = Modifier.weight(1f)) { Text("计划与目标") }
    }
    val pending = data.notices.count { !it.ignored && it.entry == null }
    if (pending > 0) Card(onClick = inbox, modifier = Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer)) {
        ListItem(headlineContent = { Text("$pending 笔待确认") }, supportingContent = { Text("核对用途后再入账") }, trailingContent = { Text("查看 →") }, colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.secondaryContainer))
    }
    val due = data.due().size
    if (due > 0) TextButton(onClick = plans) { Text("$due 期计划待处理 →") }
}
