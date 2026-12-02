package com.yueji.android.preview

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import java.time.*
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.core.tween
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack

@Composable fun Choice(label: String, value: String, options: List<Pair<String, String>>, select: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(onClick = { expanded = true }, modifier = Modifier.fillMaxWidth()) { Text("$label：${options.firstOrNull { it.first == value }?.second ?: "请选择"}") }
        DropdownMenu(expanded, { expanded = false }) { options.forEach { (id, title) -> DropdownMenuItem(text = { Text(title) }, onClick = { select(id); expanded = false }) } }
    }
}
@OptIn(ExperimentalMaterial3Api::class)
@Composable fun EditPage(title: String, busy: Boolean, close: () -> Unit, save: (() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    var entered by remember { mutableStateOf(false) }
    val duration = motionMillis(220)
    LaunchedEffect(Unit) { entered = true }
    Dialog(onDismissRequest = { if (!busy) close() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            AnimatedVisibility(entered || duration == 0, enter = fadeIn(tween(duration)) + slideInVertically(tween(duration)) { it / 12 }) {
            Column(Modifier.safeDrawingPadding().imePadding()) {
                TopAppBar(title = { Text(title) }, navigationIcon = { IconButton(enabled = !busy, onClick = close) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "返回") } }, windowInsets = WindowInsets(0,0,0,0))
                Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(14.dp), content = content)
                if (save != null) Button(enabled = !busy, onClick = save, modifier = Modifier.fillMaxWidth().padding(20.dp)) { Text(if (busy) "正在保存…" else "确认保存") }
            }
            }
        }
    }
}
@Composable fun Field(label: String, text: String, change: (String) -> Unit) = OutlinedTextField(text, change, label = { Text(label) }, singleLine = true, modifier = Modifier.fillMaxWidth())
@Composable fun Toggle(label: String, value: Boolean, change: (Boolean) -> Unit) { Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { Text(label, modifier = Modifier.weight(1f).padding(top = 12.dp)); Switch(value, change) } }

@Composable fun AccountEditor(original: Account?, busy: Boolean, close: () -> Unit, save: (Account) -> Unit, delete: (Account) -> Unit) {
    var name by remember { mutableStateOf(original?.name ?: "") }
    var opening by remember { mutableStateOf(amount(original?.opening ?: 0)) }
    var error by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf(false) }
    EditPage(if (original == null) "添加账户" else "编辑账户", busy, close, {
        try { save(Account(original?.id ?: java.util.UUID.randomUUID().toString(), name.trim(), parseMoney(opening, true, true))) } catch (e: Exception) { error = e.message }
    }) {
        Field("账户名称", name) { name = it }; Field("期初余额（RM）", opening) { opening = it }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        if (original != null) TextButton(enabled = !busy, onClick = { deleting = true }) { Text("删除账户") }
    }
    if (deleting && original != null) ConfirmDelete({ deleting = false }, { deleting = false; delete(original) })
}
@Composable fun ConfirmDelete(close: () -> Unit, confirm: () -> Unit) = AlertDialog(onDismissRequest = close, title = { Text("确认删除？") }, text = { Text("余额会重新计算。存在后续关联记录时，需要先撤销后续记录。") }, confirmButton = { TextButton(onClick = confirm) { Text("删除") } }, dismissButton = { TextButton(onClick = close) { Text("取消") } })

@Composable fun TransactionEditor(data: Ledger, original: Entry?, notice: Notice?, initialKind: EntryKind, initialRelated: String?, initialPerson: String?, busy: Boolean, close: () -> Unit, save: (Entry) -> Unit) {
    var kind by remember { mutableStateOf(original?.kind ?: initialKind) }
    var name by remember { mutableStateOf(original?.name ?: notice?.title.orEmpty()) }
    var value by remember { mutableStateOf(original?.let { amount(it.cents) } ?: notice?.cents?.let { amount(it) } ?: "") }
    var account by remember { mutableStateOf(original?.account ?: notice?.account ?: data.accounts.firstOrNull()?.id.orEmpty()) }
    var destination by remember { mutableStateOf(original?.destination ?: data.accounts.firstOrNull { it.id != account }?.id.orEmpty()) }
    var person by remember { mutableStateOf(original?.person ?: initialPerson ?: data.people.firstOrNull()?.id.orEmpty()) }
    var payer by remember { mutableStateOf(original?.payer ?: "") }
    var related by remember { mutableStateOf(original?.related ?: initialRelated ?: "") }
    var category by remember { mutableStateOf(original?.category ?: "其他") }
    var outside by remember { mutableStateOf(original?.outsideBudget ?: false) }
    var date by remember { mutableStateOf(Instant.ofEpochMilli(original?.date ?: notice?.date ?: System.currentTimeMillis()).atZone(ZoneId.systemDefault()).toLocalDate().toString()) }
    var shares by remember { mutableStateOf(original?.shares?.mapValues { amount(it.value) } ?: emptyMap<String, String>()) }
    var selected by remember(person) { mutableStateOf(data.debts().filter { it.person == person }.map { it.bill }.toSet()) }
    var credit by remember { mutableStateOf(false) }
    var toPayer by remember { mutableStateOf(false) }
    var rounding by remember { mutableStateOf(false) }
    var customRefund by remember { mutableStateOf(false) }
    var refundShares by remember { mutableStateOf(emptyMap<String, String>()) }
    var items by remember { mutableStateOf(original?.items ?: emptyList()) }
    var itemAmounts by remember { mutableStateOf<Map<String, String>>(original?.items?.associate { it.id to amount(it.cents) } ?: emptyMap()) }
    var itemSection by remember { mutableStateOf(original?.items?.isNotEmpty() == true) }
    var place by remember { mutableStateOf(original?.place.orEmpty()) }
    var allocation by remember { mutableStateOf(amount(original?.budgetAllocation ?: 0)) }
    var error by remember { mutableStateOf<String?>(null) }
    EditPage(if (original != null) "编辑账目" else "记一笔", busy, close, {
        try {
            val day = LocalDate.parse(date); require(!day.isAfter(LocalDate.now())) { "日期不能晚于今天" }
            val timestamp = if (original != null && day == Instant.ofEpochMilli(original.date).atZone(ZoneId.systemDefault()).toLocalDate()) original.date else day.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
            val cents = if (kind == EntryKind.OFFSET) 0 else parseMoney(value)
            val entry = when {
                kind in settlementKinds -> data.settlementDraft(person, selected, kind, cents, account, timestamp, credit)
                kind == EntryKind.REFUND -> data.refundDraft(data.entries.firstOrNull { it.id == related } ?: error("请选择原账目"), cents, account, timestamp, toPayer).let { if (customRefund) it.copy(shares = refundShares.mapValues { parseMoney(it.value, true) }.filterValues { it > 0 }) else it }
                else -> Entry(id = original?.id ?: java.util.UUID.randomUUID().toString(), kind = kind, name = name.trim().ifEmpty { kind.label() }, cents = cents,
                    account = if (kind == EntryKind.EXPENSE && payer.isNotEmpty()) "" else account,
                    destination = if (kind == EntryKind.TRANSFER) destination else null, date = timestamp, outsideBudget = kind == EntryKind.EXPENSE && outside,
                    category = category, shares = if (kind == EntryKind.EXPENSE) shares.mapValues { parseMoney(it.value) } else emptyMap(),
                    payer = payer.takeIf { kind == EntryKind.EXPENSE && it.isNotEmpty() }, person = person.takeIf { kind in setOf(EntryKind.LEND, EntryKind.BORROW) }, related = related.takeIf { kind == EntryKind.REIMBURSEMENT },
                    rounding = if (kind == EntryKind.REIMBURSEMENT && rounding) maxOf(0, cents - data.claimRemaining(data.claims.first { it.expense == related })) else 0,
                    items = if (kind == EntryKind.EXPENSE) items.map { it.copy(cents = parseMoney(itemAmounts[it.id] ?: "")) } else emptyList(), place = if (kind == EntryKind.EXPENSE) place.trim() else "",
                    budgetAllocation = if (kind == EntryKind.INCOME) parseMoney(allocation, true) else 0, occurrence = original?.occurrence)
            }
            save(entry)
        } catch (e: Exception) { error = e.message ?: "请检查填写内容" }
    }) {
        if (original == null) Choice("用途", kind.name, EntryKind.entries.map { it.name to it.label() }) { kind = EntryKind.valueOf(it); related = "" }
        else Text(kind.label(), style = MaterialTheme.typography.titleMedium)
        if (notice != null) Text("来自 ${notice.source} · ${money(notice.cents ?: 0)}${if (notice.duplicate) " · 可能重复，请先核对账本" else ""}")
        if (kind !in settlementKinds && kind != EntryKind.REFUND) Field("名称", name) { name = it }
        if (kind != EntryKind.OFFSET) Field("实际金额（RM）", value) { value = it }
        if (kind == EntryKind.INCOME) {
            Field("加入当月预算（RM，可填 0）", allocation) { allocation = it }
            TextButton(onClick = { allocation = value }) { Text("全部加入预算") }
        }
        if (kind == EntryKind.EXPENSE) {
            Choice("分类", category, listOf("餐饮", "交通", "购物", "账单", "娱乐", "医疗", "其他").map { it to it }) { category = it }
            Choice("谁付款", payer, listOf("" to "我") + data.people.map { it.id to it.name }) { payer = it; shares = emptyMap() }
        }
        if (kind != EntryKind.OFFSET && !(kind == EntryKind.EXPENSE && payer.isNotEmpty()) && !(kind == EntryKind.REFUND && toPayer)) Choice(if (kind == EntryKind.TRANSFER) "转出账户" else "资金账户", account, data.accounts.map { it.id to it.name }) { account = it }
        if (kind == EntryKind.TRANSFER) Choice("转入账户", destination, data.accounts.filter { it.id != account }.map { it.id to it.name }) { destination = it }
        if (kind == EntryKind.EXPENSE) {
            Toggle("不计入预算", outside) { outside = it }
            Text("分摊（可选）", style = MaterialTheme.typography.titleMedium)
            if (data.people.isEmpty()) Text("先到分账页添加对象。")
            data.people.filter { payer.isEmpty() || it.id == payer }.forEach { p ->
                Toggle(p.name, p.id in shares) { shares = if (it) shares + (p.id to "0.00") else shares - p.id }
                if (p.id in shares) Field("${p.name} 的份额（RM）", shares.getValue(p.id)) { shares = shares + (p.id to it) }
            }
            if (shares.isNotEmpty()) OutlinedButton(onClick = {
                try { val equal = prorate(parseMoney(value), (shares.keys + "@self").associateWith { parseMoney(value) }); shares = equal.filterKeys { it != "@self" }.mapValues { amount(it.value) } }
                catch (e: Exception) { error = e.message }
            }) { Text("我与所选对象平均分") }
            Text("剩余金额是我承担的份额。", style = MaterialTheme.typography.bodySmall)
            TextButton(onClick = { itemSection = !itemSection }) { Text(if (itemSection) "收起物品和地点" else "物品和地点（可选）") }
            if (itemSection) {
                Field("消费地点", place) { place = it }
                items.forEach { item -> key(item.id) {
                    Field("物品名称", item.name) { text -> items = items.map { if (it.id == item.id) it.copy(name = text) else it } }
                    Field("物品金额（RM）", itemAmounts[item.id].orEmpty()) { text -> itemAmounts = itemAmounts + (item.id to text) }
                    Choice("物品分类", item.category, listOf("餐饮", "交通", "购物", "账单", "娱乐", "医疗", "其他").map { it to it }) { selectedCategory -> items = items.map { if (it.id == item.id) it.copy(category = selectedCategory) else it } }
                    TextButton(onClick = { items = items.filterNot { it.id == item.id }; itemAmounts = itemAmounts - item.id }) { Text("移除此物品") }
                } }
                if (items.size < 100) OutlinedButton(onClick = { val item = PurchaseItem(name = "", cents = 0, category = category); items = items + item; itemAmounts = itemAmounts + (item.id to "") }) { Text("添加物品") }
                if (items.isNotEmpty()) Text("物品合计须等于总金额，分类统计按我的净消费分配。", style = MaterialTheme.typography.bodySmall)
            }
        }
        if (kind in settlementKinds + setOf(EntryKind.LEND, EntryKind.BORROW)) {
            Choice("对象", person, data.people.map { it.id to it.name }) { person = it }
            if (kind in settlementKinds) {
                val debts = data.debts().filter { it.person == person }
                if (debts.isEmpty()) Text("该对象没有待结清账目。")
                debts.forEach { debt -> Toggle("${data.entries.first { it.id == debt.bill }.name}\n${if (debt.cents > 0) "对方欠我" else "我需付给对方"} ${money(kotlin.math.abs(debt.cents))}", debt.bill in selected) { selected = if (it) selected + debt.bill else selected - debt.bill } }
                val net = debts.filter { it.bill in selected }.sumOf { it.cents }
                Text("所选净额：${if (net >= 0) "应收" else "应付"} ${money(kotlin.math.abs(net))}")
                if (kind == EntryKind.RECEIVE) Toggle("多收的部分保留为待退余额", credit) { credit = it }
                Text("原收款保留；抵扣和退钱不会再次计入消费。", style = MaterialTheme.typography.bodySmall)
            }
        }
        if (kind in setOf(EntryKind.REFUND, EntryKind.REIMBURSEMENT)) {
            val options = data.entries.filter { it.kind == EntryKind.EXPENSE && if (kind == EntryKind.REFUND) data.refunds(it.id).sumOf { r -> r.cents } < it.cents else data.claims.any { c -> c.expense == it.id && data.claimRemaining(c) > 0 } }
            Choice("原账目", related, options.map { it.id to "${it.name} · ${displayDate(it.date)}" }) { related = it }
            if (kind == EntryKind.REFUND) {
                val parent = data.entries.find { it.id == related }
                if (parent?.payer != null) Toggle("退款由原代付人收到", toPayer) { toPayer = it }
                if (parent != null && parent.shares.isNotEmpty()) {
                    Toggle("自定义每个人退款份额", customRefund) { customRefund = it; refundShares = emptyMap() }
                    if (customRefund) parent.shares.keys.forEach { id -> Field("${data.people.first { it.id == id }.name} 退款（RM）", refundShares[id] ?: "0.00") { refundShares = refundShares + (id to it) } }
                }
                Text("退款按尚未退款的份额分配；已付清的对象会产生待退金额。", style = MaterialTheme.typography.bodySmall)
            } else data.claims.find { it.expense == related }?.let { Text("${it.recipient} · 待收 ${money(data.claimRemaining(it))}"); Toggle("多收到的金额记作尾差", rounding) { rounding = it } }
        }
        Field("日期（yyyy-MM-dd）", date) { date = it }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        Spacer(Modifier.height(16.dp))
    }
}
