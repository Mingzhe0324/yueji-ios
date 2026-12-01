package com.yueji.android.preview

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.LocalDate

@Composable fun PlanPage(data: Ledger, busy: Boolean, close: () -> Unit, change: ((Ledger) -> Ledger) -> Unit) {
    var form by remember { mutableStateOf("") }
    var recurring by remember { mutableStateOf<Recurring?>(null) }
    var goal by remember { mutableStateOf<SavingGoal?>(null) }
    var similar by remember { mutableStateOf<Due?>(null) }
    EditPage("计划与目标", busy, close) {
        Text("到期账单", style = MaterialTheme.typography.titleLarge)
        val dues = data.due()
        if (dues.isEmpty()) Text("没有到期计划")
        dues.take(30).forEach { due -> Card(Modifier.fillMaxWidth()) { Column(Modifier.padding(16.dp)) {
            Text("${due.template.name} · ${money(due.template.cents)}")
            Text(due.date.toString())
            val matches = data.dueMatches(due)
            if (matches.isEmpty()) TextButton(enabled = !busy, onClick = { change { it.postDue(due) } }) { Text("已实际收付，记录本期") }
            else {
                matches.forEach { entry -> TextButton(enabled = !busy, onClick = { change { it.linkDue(due, entry.id) } }) { Text("关联已有账目：${entry.name}") } }
                TextButton(enabled = !busy, onClick = { similar = due }) { Text("这些都不是本期付款") }
            }
        } } }
        if (dues.size > 30) Text("先处理以上 30 期，再显示后续未处理计划。")
        Text("计划不会自动扣账户；若通知已记账，请先关联或检查，避免重复。", style = MaterialTheme.typography.bodySmall)
        OutlinedButton(onClick = { recurring = null; form = "recurring" }) { Text("添加周期账单") }
        data.recurring.forEach { r -> TextButton(onClick = { recurring = r; form = "recurring" }) { Text("${r.name} · ${if (r.enabled) "启用" else "暂停"}") } }
        Text("储蓄目标", style = MaterialTheme.typography.titleLarge)
        OutlinedButton(onClick = { goal = null; form = "goal" }) { Text("添加储蓄目标") }
        data.goals.forEach { g ->
            val balance = data.balance(g.account)
            Card(onClick = { goal = g; form = "goal" }, modifier = Modifier.fillMaxWidth()) { Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(g.name, style = MaterialTheme.typography.titleMedium)
                Text("${money(balance)} / ${money(g.target)}")
                LinearProgressIndicator(progress = { (balance.toDouble() / g.target).toFloat().coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth())
                Text("按 ${data.accounts.first { it.id == g.account }.name} 的实际余额计算", style = MaterialTheme.typography.bodySmall)
            } }
        }
    }
    if (form == "recurring") RecurringEditor(data, recurring, busy, { form = "" }, { r -> change { it.save(r) } }, { r -> change { it.copy(recurring = it.recurring.filterNot { row -> row.id == r.id }).checked() } })
    if (form == "goal") GoalEditor(data, goal, busy, { form = "" }, { g -> change { it.save(g) } }, { g -> change { it.copy(goals = it.goals.filterNot { row -> row.id == g.id }).checked() } })
    similar?.let { due -> AlertDialog(onDismissRequest = { similar = null }, title = { Text("另记一笔实际付款？") }, text = { Text("同一天已有相同账户、金额的记录。只有确实另付过这笔钱，才新增记账。") }, confirmButton = { TextButton(enabled = !busy, onClick = { similar = null; change { it.postDue(due, true) } }) { Text("确实另付过，新增") } }, dismissButton = { TextButton(onClick = { similar = null }) { Text("返回核对") } }) }
}

@Composable private fun RecurringEditor(data: Ledger, original: Recurring?, busy: Boolean, close: () -> Unit, save: (Recurring) -> Unit, delete: (Recurring) -> Unit) {
    var name by remember { mutableStateOf(original?.name.orEmpty()) }
    var amount by remember { mutableStateOf(original?.let { amount(it.cents) }.orEmpty()) }
    var account by remember { mutableStateOf(original?.account ?: data.accounts.firstOrNull()?.id.orEmpty()) }
    var start by remember { mutableStateOf(original?.start ?: LocalDate.now().toString()) }
    var every by remember { mutableStateOf(original?.every ?: RepeatEvery.MONTH) }
    var kind by remember { mutableStateOf(original?.kind ?: EntryKind.EXPENSE) }
    var enabled by remember { mutableStateOf(original?.enabled ?: true) }
    var error by remember { mutableStateOf<String?>(null) }
    EditPage("周期账单", busy, close, {
        try { save(Recurring(original?.id ?: java.util.UUID.randomUUID().toString(), name.trim(), parseMoney(amount), account, kind, start, every, enabled)) } catch (e: Exception) { error = e.message }
    }) {
        Field("名称", name) { name = it }; Field("金额（RM）", amount) { amount = it }
        Choice("类型", kind.name, listOf(EntryKind.EXPENSE, EntryKind.INCOME).map { it.name to it.label() }) { kind = EntryKind.valueOf(it) }
        Choice("账户", account, data.accounts.map { it.id to it.name }) { account = it }
        Choice("重复", every.name, listOf("WEEK" to "每周", "MONTH" to "每月", "YEAR" to "每年")) { every = RepeatEvery.valueOf(it) }
        Field("第一期日期（yyyy-MM-dd）", start) { start = it }; Toggle("启用", enabled) { enabled = it }
        Text("每月按最初日期安排；短月取月末，下个月恢复原日期。", style = MaterialTheme.typography.bodySmall)
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        if (original != null) TextButton(enabled = !busy, onClick = { delete(original) }) { Text("删除计划（保留已记账目）") }
    }
}
@Composable private fun GoalEditor(data: Ledger, original: SavingGoal?, busy: Boolean, close: () -> Unit, save: (SavingGoal) -> Unit, delete: (SavingGoal) -> Unit) {
    var name by remember { mutableStateOf(original?.name.orEmpty()) }; var target by remember { mutableStateOf(original?.let { amount(it.target) }.orEmpty()) }
    var account by remember { mutableStateOf(original?.account ?: data.accounts.firstOrNull()?.id.orEmpty()) }; var error by remember { mutableStateOf<String?>(null) }
    EditPage("储蓄目标", busy, close, { try { save(SavingGoal(original?.id ?: java.util.UUID.randomUUID().toString(), name.trim(), parseMoney(target), account)) } catch (e: Exception) { error = e.message } }) {
        Field("目标名称", name) { name = it }; Field("目标金额（RM）", target) { target = it }
        Choice("储蓄账户", account, data.accounts.map { it.id to it.name }) { account = it }
        Text("目标不会另外扣款。把钱转入这个账户后，进度随余额更新。")
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        if (original != null) TextButton(enabled = !busy, onClick = { delete(original) }) { Text("删除目标（保留账户和账目）") }
    }
}
