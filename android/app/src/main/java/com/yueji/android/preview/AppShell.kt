package com.yueji.android.preview

import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.AccountBox
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Settings
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.graphics.Color
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.ui.platform.LocalView
import kotlinx.coroutines.*
import java.time.YearMonth
import kotlin.math.abs

@Composable fun AppShell(store: LedgerStore) {
    val context = LocalContext.current
    val view = LocalView.current
    val appearance = LocalAppearance.current
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<Ledger?>(null) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var loadFailed by remember { mutableStateOf(false) }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var page by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { MainActivity.inboxRequest.collect { if (it > 0) { page = "inbox"; MainActivity.inboxRequest.value = 0 } } }
    var currentEntry by remember { mutableStateOf<Entry?>(null) }
    var currentAccount by remember { mutableStateOf<Account?>(null) }
    var currentPerson by remember { mutableStateOf<Person?>(null) }
    var notice by remember { mutableStateOf<Notice?>(null) }
    var initialKind by remember { mutableStateOf(EntryKind.EXPENSE) }
    var initialRelated by remember { mutableStateOf<String?>(null) }
    var pendingRestore by remember { mutableStateOf<Ledger?>(null) }
    var deleting by remember { mutableStateOf<Entry?>(null) }
    var search by rememberSaveable { mutableStateOf("") }
    var limit by remember { mutableIntStateOf(100) }
    var reportMonth by remember { mutableStateOf(YearMonth.now()) }
    var backupRevision by remember { mutableIntStateOf(0) }
    val backupPrefs = remember { context.getSharedPreferences("automatic-backup", 0) }
    LaunchedEffect(Unit) {
        LedgerStore.changes.collect {
            try { data = withContext(Dispatchers.IO) { store.read() }; loadFailed = false }
            catch (e: Exception) { loadFailed = true; message = "读取失败，原账本已保留：${e.message}" }
        }
    }
    fun change(transform: (Ledger) -> Ledger) {
        if (busy || data == null) return
        busy = true
        scope.launch {
            try {
                val previous = data
                val next = withContext(Dispatchers.IO) { store.change(transform) }
                data = next; page = ""
                val added = next.entries.filter { e -> previous?.entries?.none { it.id == e.id } == true }
                if (added.size == 1) LedgerFeedback.play(context, added.single().feedbackDirection())
                if (appearance.haptics) view.performHapticFeedback(android.view.HapticFeedbackConstants.CONFIRM)
            }
            catch (e: Exception) { message = e.message ?: "保存失败" }
            finally { busy = false }
        }
    }
    fun create(kind: EntryKind = EntryKind.EXPENSE, related: String? = null, person: Person? = null, n: Notice? = null) {
        currentEntry = null; initialKind = kind; initialRelated = related; currentPerson = person; notice = n; page = "entry"
    }
    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) scope.launch {
            try { withContext(Dispatchers.IO) { val text = LedgerStore.encode(store.read()); context.contentResolver.openOutputStream(uri, "wt")?.use { it.write(text.toByteArray(Charsets.UTF_8)) } ?: error("无法写入所选位置") }; message = "备份已导出" }
            catch (e: Exception) { message = "导出失败：${e.message}" }
        }
    }
    val restore = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            try { pendingRestore = withContext(Dispatchers.IO) { context.contentResolver.openInputStream(uri)?.use { LedgerStore.decode(LedgerStore.readBounded(it).toString(Charsets.UTF_8)) } ?: error("无法读取文件") } }
            catch (e: Exception) { message = "无法恢复：${e.message}" }
        }
    }
    val exportCsv = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        if (uri != null) scope.launch { try { withContext(Dispatchers.IO) { context.contentResolver.openOutputStream(uri, "wt")?.use { it.write(("\uFEFF" + store.read().csv()).toByteArray(Charsets.UTF_8)) } ?: error("无法写入") }; message = "CSV 已导出" } catch (e: Exception) { message = "导出失败：${e.message}" } }
    }
    val chooseBackupFolder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            try {
                context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                backupPrefs.edit().putString("folder", uri.toString()).putBoolean("enabled", true).apply(); backupRevision++
                scope.launch { try { val bytes = withContext(Dispatchers.IO) { LedgerStore.encode(store.read()).toByteArray(Charsets.UTF_8) }; AutoBackup.queue(context, bytes) } catch (e: Exception) { message = e.message } }
            } catch (e: Exception) { message = "无法保留文件夹访问权限：${e.message}" }
        }
    }
    Scaffold(bottomBar = {
        Surface(modifier = Modifier.navigationBarsPadding().padding(horizontal = 18.dp, vertical = 8.dp), shape = RoundedCornerShape(40.dp), color = MaterialTheme.colorScheme.surface.copy(alpha = .96f), shadowElevation = 3.dp) {
            NavigationBar(containerColor = Color.Transparent, windowInsets = WindowInsets(0,0,0,0)) { listOf("概览", "账本", "账户", "分账", "设置").forEachIndexed { index, title ->
                NavigationBarItem(selected = tab == index, onClick = {
                    if (tab != index && appearance.haptics) view.performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK)
                    tab = index
                }, icon = { Icon(listOf(Icons.Default.Home, Icons.Default.List, Icons.Default.AccountBox, Icons.Default.Person, Icons.Default.Settings)[index], contentDescription = null) }, label = { Text(title) },
                    colors = NavigationBarItemDefaults.colors(selectedIconColor = MaterialTheme.colorScheme.onSurface, selectedTextColor = MaterialTheme.colorScheme.onSurface))
            } }
        }
    }) { padding ->
        Box(Modifier.fillMaxSize()) {
        AmbientBackground(tab)
        Crossfade(targetState = tab, animationSpec = tween(if (appearance.animations && android.animation.ValueAnimator.areAnimatorsEnabled()) 180 else 0), label = "tab") { displayedTab ->
        key(displayedTab) {
        Column(Modifier.padding(padding).padding(horizontal = 20.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Spacer(Modifier.height(8.dp))
            Text(listOf("月记", "账本", "账户", "分账", "设置")[displayedTab], style = MaterialTheme.typography.headlineLarge)
            val ledger = data
            if (ledger == null) {
                Text(if (loadFailed) "账本未能打开。可以重试或从已导出的备份恢复，原文件会另存保留。" else "正在打开账本…")
                OutlinedButton(onClick = { LedgerStore.changes.value += 1 }) { Text("重新读取") }
                if (loadFailed) OutlinedButton(onClick = { restore.launch(arrayOf("application/json", "text/plain", "application/octet-stream")) }) { Text("从备份恢复") }
            } else when (displayedTab) {
                0 -> {
                    Text("${when (java.time.LocalTime.now().hour) { in 5..11 -> "早上好"; in 12..17 -> "下午好"; else -> "晚上好" }}，记下今天的生活。")
                    Card(Modifier.fillMaxWidth()) { Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        fun shown(cents: Long) = if (appearance.hiddenAmounts) "••••" else money(cents)
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text("总余额")
                            TextButton(onClick = { appearancePreferences(context).edit().putBoolean("hiddenAmounts", !appearance.hiddenAmounts).apply() }) { Text(if (appearance.hiddenAmounts) "显示金额" else "隐藏金额") }
                        }
                        Text(shown(ledger.accounts.sumOf { ledger.balance(it.id) }), style = MaterialTheme.typography.headlineLarge)
                        Text("本月收入  ${shown(ledger.monthly(EntryKind.INCOME, YearMonth.now()))}")
                        Text("本月个人支出  ${shown(ledger.monthly(EntryKind.EXPENSE, YearMonth.now()))}")
                        if (ledger.effectiveBudget(YearMonth.now()) > 0) Text("预算剩余  ${shown(ledger.effectiveBudget(YearMonth.now()) - ledger.monthly(EntryKind.EXPENSE, YearMonth.now(), true))}")
                    } }
                    Button(enabled = !busy, onClick = { if (ledger.accounts.isEmpty()) { currentAccount = null; page = "account" } else create() }) { Text(if (ledger.accounts.isEmpty()) "添加第一个账户" else "记一笔") }
                    OutlinedButton(onClick = { page = "reports" }) { Text("查看收支统计") }
                    val pending = ledger.notices.count { !it.ignored && it.entry == null }
                    if (pending > 0) OutlinedButton(onClick = { page = "inbox" }) { Text("待处理 · $pending") }
                    val dueCount = ledger.due().size
                    if (dueCount > 0) OutlinedButton(onClick = { page = "plans" }) { Text("到期计划 · $dueCount") }
                    Text("最近交易", style = MaterialTheme.typography.titleLarge)
                    ledger.entries.sortedByDescending { it.date }.take(5).forEach { e -> EntryCard(ledger, e, appearance.hiddenAmounts) { currentEntry = e; page = "detail" } }
                }
                1 -> {
                    Button(enabled = !busy, onClick = { create() }) { Text("记一笔") }
                    Field("搜索账目、分类", search) { search = it; limit = 100 }
                    val rows = ledger.entries.filter { search.isBlank() || it.name.contains(search, true) || it.category.contains(search, true) }.sortedByDescending { it.date }
                    rows.take(limit).groupBy { displayDate(it.date) }.forEach { (date, group) ->
                        Text(date, style = MaterialTheme.typography.labelLarge)
                        group.forEach { e -> EntryCard(ledger, e) { currentEntry = e; page = "detail" } }
                    }
                    if (rows.isEmpty()) Text("还没有账目")
                    if (rows.size > limit) TextButton(onClick = { limit += 100 }) { Text("显示更多") }
                }
                2 -> {
                    Button(onClick = { currentAccount = null; page = "account" }) { Text("添加账户") }
                    ledger.accounts.forEach { a -> Card(onClick = { currentAccount = a; page = "account" }, modifier = Modifier.fillMaxWidth()) { Column(Modifier.padding(20.dp)) { Text(a.name, style = MaterialTheme.typography.titleMedium); Text(money(ledger.balance(a.id))) } } }
                    if (ledger.accounts.size >= 2) OutlinedButton(onClick = { create(EntryKind.TRANSFER) }) { Text("账户互转") }
                }
                3 -> {
                    Button(onClick = { currentPerson = null; page = "person-edit" }) { Text("添加对象") }
                    val debts = ledger.debts()
                    ledger.people.forEach { p ->
                        val net = debts.filter { it.person == p.id }.sumOf { it.cents }
                        Card(onClick = { currentPerson = p; page = "person" }, modifier = Modifier.fillMaxWidth()) { Column(Modifier.padding(20.dp)) { Text(p.name, style = MaterialTheme.typography.titleMedium); Text(if (net == 0L) "已结清" else "${if (net > 0) "对方还需给我" else "我还需给对方"} ${money(abs(net))}") } }
                    }
                    if (ledger.claims.isNotEmpty()) {
                        Text("报销", style = MaterialTheme.typography.titleLarge)
                        ledger.claims.forEach { c -> TextButton(onClick = { currentEntry = ledger.entries.first { it.id == c.expense }; page = "detail" }) { Text("${c.recipient} · 待收 ${money(ledger.claimRemaining(c))}") } }
                    }
                }
                4 -> {
                    OutlinedButton(onClick = { page = "appearance" }) { Text("外观与反馈") }
                    OutlinedButton(onClick = { page = "budget" }) { Text("每月预算") }
                    OutlinedButton(onClick = { page = "plans" }) { Text("周期账单与储蓄目标") }
                    OutlinedButton(onClick = { page = "notifications" }) { Text("自动记账设置") }
                    OutlinedButton(onClick = { page = "inbox" }) { Text("待处理通知") }
                    OutlinedButton(onClick = { export.launch("YueJi-Android-${java.time.LocalDate.now()}.json") }) { Text("导出备份") }
                    OutlinedButton(onClick = { page = "auto-backup"; backupRevision++ }) { Text("自动备份文件夹") }
                    OutlinedButton(onClick = { restore.launch(arrayOf("application/json", "text/plain", "application/octet-stream")) }) { Text("从备份恢复") }
                    Text("备份包含账目与已接收的通知原文，请保存在自己的文件夹。", style = MaterialTheme.typography.bodySmall)
                    Text("Android 测试版 0.3 · 本地账本\n尚未开放 iPhone 云同步、PDF 核对、自动停车与投资研究。", style = MaterialTheme.typography.bodySmall)
                }
            }
            Spacer(Modifier.height(20.dp))
        }
        } } }
    }
    val ledger = data
    if (ledger != null) when (page) {
        "appearance" -> AppearancePage { page = "" }
        "account" -> AccountEditor(currentAccount, busy, { page = "" }, { account -> change { it.save(account) } }, { account -> change { it.deleteAccount(account.id) } })
        "entry" -> TransactionEditor(ledger, currentEntry, notice, initialKind, initialRelated, currentPerson?.id, busy, { page = "" }) { entry ->
            val noticeID = notice?.id; val old = currentEntry
            change { live ->
                if (old != null) require(live.entries.find { it.id == old.id } == old) { "账目已改变，请重新打开" }
                if (noticeID != null) live.confirmNotice(noticeID, entry) else live.save(entry)
            }
        }
        "detail" -> ledger.entries.find { it.id == currentEntry?.id }?.let { e ->
            EditPage("账目详情", busy, { page = "" }) {
                Text(e.name, style = MaterialTheme.typography.headlineMedium); Text(money(e.cents), style = MaterialTheme.typography.headlineLarge)
                Text("${e.kind.label()} · ${displayDate(e.date)}")
                if (e.place.isNotBlank()) Text("地点：${e.place}")
                e.items.forEach { item -> Text("${item.name} · ${item.category} · ${money(item.cents)}") }
                if (e.rounding > 0) Text("其中尾差 ${money(e.rounding)}")
                Text(ledger.accounts.find { it.id == e.account }?.name ?: "由 ${ledger.people.find { it.id == e.payer }?.name ?: "双方抵扣"} 处理")
                e.related?.let { id -> Text("关联：${ledger.entries.first { it.id == id }.name}") }
                if (e.kind == EntryKind.EXPENSE) {
                    Text("我的净费用 ${money(ledger.personalNet(e))}")
                    e.shares.forEach { (p, c) -> Text("${ledger.people.first { it.id == p }.name} · ${money(c)}") }
                    OutlinedButton(onClick = { create(EntryKind.REFUND, e.id) }) { Text("记录商家退款") }
                    OutlinedButton(onClick = { currentEntry = e; page = "claim" }) { Text(if (ledger.claims.any { it.expense == e.id }) "管理报销" else "设置报销") }
                }
                val links = ledger.entries.filter { it.related == e.id || e.id in it.applications || it.id in e.applications }
                if (links.isNotEmpty()) Text("关联记录", style = MaterialTheme.typography.titleMedium)
                links.forEach { linked -> TextButton(onClick = { currentEntry = linked }) { Text("${linked.kind.label()} · ${money(linked.cents)} · ${displayDate(linked.date)}") } }
                if (e.kind in setOf(EntryKind.EXPENSE, EntryKind.INCOME, EntryKind.TRANSFER, EntryKind.LEND, EntryKind.BORROW) && e.notice == null) OutlinedButton(onClick = { notice = null; currentEntry = e; page = "entry" }) { Text("编辑") }
                TextButton(enabled = !busy, onClick = { deleting = e }) { Text("删除／撤销这笔记录") }
            }
        }
        "inbox" -> EditPage("待处理", busy, { page = "" }) {
            val pending = ledger.notices.filter { !it.ignored && it.entry == null }
            if (pending.isEmpty()) Text("没有待处理通知")
            pending.sortedByDescending { it.date }.forEach { n -> Card(Modifier.fillMaxWidth()) { Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(n.title); Text(money(n.cents ?: 0)); Text(displayDate(n.date)); Text(n.body, style = MaterialTheme.typography.bodySmall)
                if (n.duplicate) Text("可能与已有记录重复，请核对后再处理。", color = MaterialTheme.colorScheme.error)
                Row { TextButton(onClick = { create(n.kind ?: EntryKind.EXPENSE, n = n) }) { Text("确认用途") }; TextButton(enabled = !busy, onClick = { change { it.ignoreNotice(n.id) } }) { Text("忽略") } }
                if (ledger.entries.any { it.kind == EntryKind.TRANSFER && it.cents == n.cents }) TextButton(onClick = { notice = n; page = "link-transfer" }) { Text("关联已记的账户互转") }
            } } }
        }
        "link-transfer" -> notice?.let { n -> EditPage("关联已有转账", busy, { page = "inbox" }) {
            Text("关联后不再重复增减账户余额。")
            ledger.entries.filter { it.kind == EntryKind.TRANSFER && it.cents == n.cents && n.account in listOf(it.account, it.destination) && abs(dayStart(n.date) - dayStart(it.date)) <= 86_400_000 }.forEach { transfer ->
                OutlinedButton(enabled = !busy, onClick = { change { it.linkTransferNotice(n.id, transfer.id) } }) { Text("${transfer.name} · ${money(transfer.cents)} · ${displayDate(transfer.date)}") }
            }
        } }
        "person-edit" -> PersonEditor(currentPerson, busy, { page = "" }) { p -> change { it.save(p) } }
        "person" -> currentPerson?.let { p -> EditPage(p.name, busy, { page = "" }) {
            val debts = ledger.debts().filter { it.person == p.id }
            val net = debts.sumOf { it.cents }
            Text(if (net == 0L) "净额已结清" else "${if (net > 0) "对方需给我" else "我需给对方"} ${money(abs(net))}", style = MaterialTheme.typography.headlineMedium)
            debts.forEach { d -> Text("${ledger.entries.first { it.id == d.bill }.name} · ${if (d.cents > 0) "待收" else "待付／待退"} ${money(abs(d.cents))}") }
            if (debts.isNotEmpty()) {
                Button(onClick = { create(if (net > 0) EntryKind.RECEIVE else if (net < 0) EntryKind.REPAY else EntryKind.OFFSET, person = p) }) { Text("记录还款／净结算") }
                if (debts.any { it.cents < 0 }) OutlinedButton(onClick = { create(EntryKind.RETURN, person = p) }) { Text("退钱给对方") }
            }
            OutlinedButton(onClick = {
                val text = buildString { appendLine("${p.name} 的账单"); debts.forEach { d -> appendLine("${ledger.entries.first { it.id == d.bill }.name}：${if (d.cents > 0) "你需付" else "退还／付给你"} ${money(abs(d.cents))}") }; append("合计：${if (net >= 0) "你需付" else "付给你"} ${money(abs(net))}") }
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "分享账单"))
            }) { Text("分享简明账单") }
            TextButton(onClick = { page = "person-edit" }) { Text("修改对象名称") }
        } }
        "claim" -> currentEntry?.let { e -> ClaimEditor(ledger, e, busy, { page = "" }, { c -> change { it.save(c) } }, { change { it.copy(claims = it.claims.filterNot { c -> c.expense == e.id }).checked() } }, { create(EntryKind.REIMBURSEMENT, e.id) }) }
        "budget" -> BudgetEditor(ledger, busy, { page = "" }) { month, default, override, limits -> change { it.saveBudgets(month, default, override, limits) } }
        "auto-backup" -> EditPage("自动备份", busy, { page = "" }) {
            Text("选择你自己的文件夹。账目修改后会保存新的备份文件，快速连续修改会合并成最新一份。")
            Text("文件含账目和通知原文，未加密。请选择可信位置；网络文件夹需由手机的文件服务完成上传。", style = MaterialTheme.typography.bodySmall)
            OutlinedButton(onClick = { chooseBackupFolder.launch(null) }) { Text("选择备份文件夹并启用") }
            key(backupRevision) {
                if (backupPrefs.getString("folder", null) != null) Toggle("自动备份", backupPrefs.getBoolean("enabled", false)) { backupPrefs.edit().putBoolean("enabled", it).apply(); backupRevision++ }
                val last = backupPrefs.getLong("last-success", 0)
                Text(if (last == 0L) "还没有成功的自动备份" else "最近成功：${displayDate(last)}")
                backupPrefs.getString("error", null)?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
            TextButton(onClick = { backupRevision++ }) { Text("刷新状态") }
            Text("强制关闭 App 前请检查备份成功状态。此功能不是 iPhone 云同步。", style = MaterialTheme.typography.bodySmall)
        }
        "plans" -> PlanPage(ledger, busy, { page = "" }, { transform -> change(transform) })
        "reports" -> EditPage("收支统计", busy, { page = "" }) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                TextButton(onClick = { reportMonth = reportMonth.minusMonths(1) }) { Text("上月") }
                Text(reportMonth.toString(), modifier = Modifier.padding(top = 12.dp))
                TextButton(enabled = reportMonth < YearMonth.now(), onClick = { reportMonth = reportMonth.plusMonths(1) }) { Text("下月") }
            }
            val spent = ledger.monthly(EntryKind.EXPENSE, reportMonth)
            Text("个人净消费 ${money(spent)}", style = MaterialTheme.typography.headlineMedium)
            Text("收入 ${money(ledger.monthly(EntryKind.INCOME, reportMonth))}")
            Text("预算内消费 ${money(ledger.monthly(EntryKind.EXPENSE, reportMonth, true))}")
            Text("当月预算 ${money(ledger.effectiveBudget(reportMonth))}")
            val budgetCategories = ledger.categories(reportMonth, true)
            ledger.categoryBudgets[reportMonth.toString()].orEmpty().forEach { (category, limit) ->
                val used = budgetCategories[category] ?: 0L
                Text("$category 预算 · ${money(used)} / ${money(limit)}${if (used > limit) " · 已超额" else ""}")
                LinearProgressIndicator(progress = { (used.toDouble() / limit).toFloat().coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth())
            }
            ledger.categories(reportMonth).forEach { (category, cents) ->
                Text("$category · ${money(cents)}")
                LinearProgressIndicator(progress = { if (spent > 0) (cents.toDouble() / spent).toFloat() else 0f }, modifier = Modifier.fillMaxWidth())
            }
            Text("退款与报销调整原消费月份；还款、借款和账户互转不计收入或消费。", style = MaterialTheme.typography.bodySmall)
            OutlinedButton(onClick = { exportCsv.launch("YueJi-ledger-${java.time.LocalDate.now()}.csv") }) { Text("导出全部账目 CSV") }
        }
        "notifications" -> NotificationSettings(ledger, { page = "" })
    }
    deleting?.let { e -> ConfirmDelete({ deleting = null }, { deleting = null; change { it.deleteEntry(e.id) } }) }
    pendingRestore?.let { restored -> AlertDialog(onDismissRequest = { pendingRestore = null }, title = { Text("替换当前账本？") }, text = { Text("备份含 ${restored.accounts.size} 个账户、${restored.entries.size} 笔账目。将替换当前数据，请先导出当前备份。") }, confirmButton = { TextButton(enabled = !busy, onClick = {
        busy = true; pendingRestore = null
        scope.launch { try { data = withContext(Dispatchers.IO) { store.replace(restored) }; page = ""; message = "恢复完成" } catch (e: Exception) { message = "恢复失败：${e.message}" } finally { busy = false } }
    }) { Text("替换并恢复") } }, dismissButton = { TextButton(onClick = { pendingRestore = null }) { Text("取消") } }) }
    message?.let { text -> AlertDialog(onDismissRequest = { message = null }, title = { Text("月记") }, text = { Text(text) }, confirmButton = { TextButton(onClick = { message = null }) { Text("知道了") } }) }
}

@Composable private fun EntryCard(ledger: Ledger, entry: Entry, hidden: Boolean = false, open: () -> Unit) {
    Card(onClick = open, modifier = Modifier.fillMaxWidth()) { Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(entry.name, style = MaterialTheme.typography.titleMedium)
        Text("${entry.kind.label()} · ${if (hidden) "••••" else money(entry.cents)}")
        if (entry.kind == EntryKind.EXPENSE) Text("我的消费 ${if (hidden) "••••" else money(ledger.personalSpending(entry))}${if (entry.outsideBudget) " · 不计预算" else ""}")
        if (entry.kind == EntryKind.TRANSFER) Text("${ledger.accounts.first { it.id == entry.account }.name} → ${ledger.accounts.first { it.id == entry.destination }.name}")
    } }
}

@Composable private fun PersonEditor(original: Person?, busy: Boolean, close: () -> Unit, save: (Person) -> Unit) {
    var name by remember { mutableStateOf(original?.name ?: "") }
    EditPage("分账对象", busy, close, { save(Person(original?.id ?: java.util.UUID.randomUUID().toString(), name.trim())) }) { Field("姓名／对象名称", name) { name = it } }
}
@Composable private fun ClaimEditor(data: Ledger, entry: Entry, busy: Boolean, close: () -> Unit, save: (Claim) -> Unit, remove: () -> Unit, receive: () -> Unit) {
    val old = data.claims.find { it.expense == entry.id }
    var recipient by remember { mutableStateOf(old?.recipient ?: "") }; var value by remember { mutableStateOf(amount(old?.cents ?: data.personalNet(entry))) }; var error by remember { mutableStateOf<String?>(null) }
    EditPage("报销", busy, close, { try { save(Claim(entry.id, recipient.trim(), parseMoney(value))) } catch (e: Exception) { error = e.message } }) {
        Field("向谁申请", recipient) { recipient = it }; Field("申请金额（RM）", value) { value = it }
        Text("报销与欠代付人的钱分开记录。")
        if (old != null) { Text("待收 ${money(data.claimRemaining(old))}"); OutlinedButton(onClick = receive) { Text("记录报销到账") }; TextButton(enabled = !busy, onClick = remove) { Text("取消报销申请") } }
        error?.let { Text(it) }
    }
}

@Composable private fun NotificationSettings(data: Ledger, close: () -> Unit) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("notification-sources", 0) }
    var revision by remember { mutableIntStateOf(0) }
    val apps by produceState<List<Pair<String, String>>>(emptyList()) {
        value = withContext(Dispatchers.IO) { context.packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0).map { it.activityInfo.packageName to it.loadLabel(context.packageManager).toString() }.distinctBy { it.first }.sortedBy { it.second } }
    }
    var app by remember { mutableStateOf("") }; var account by remember { mutableStateOf(data.accounts.firstOrNull()?.id.orEmpty()) }
    val notificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { revision++ }
    EditPage("自动记账", false, close) {
        Text("仅处理你选定 App 的新通知，通知原文留在本机。不会读取历史银行流水。")
        OutlinedButton(onClick = { context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }) { Text("打开系统通知访问授权") }
        OutlinedButton(onClick = {
            ResultNotifications.prepare(context)
            if (android.os.Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
                notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            else context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
        }) { Text("记账结果通知与声音") }
        Choice("通知 App", app, apps) { app = it }; Choice("对应资金账户", account, data.accounts.map { it.id to it.name }) { account = it }
        Button(enabled = app.isNotEmpty() && data.accounts.any { it.id == account }, onClick = { prefs.edit().putString(app, account).apply(); revision++ }) { Text("添加／更新来源") }
        key(revision) {
            prefs.all.filter { it.value is String }.forEach { (pkg, id) -> Row(Modifier.fillMaxWidth()) {
                Text("${apps.find { it.first == pkg }?.second ?: pkg} → ${data.accounts.find { it.id == id }?.name ?: "账户已删除"}", modifier = Modifier.weight(1f))
                TextButton(onClick = { prefs.edit().remove(pkg).apply(); revision++ }) { Text("移除") }
            } }
            Toggle("明确的付款通知自动记账", prefs.getBoolean("auto-expenses", false)) { prefs.edit().putBoolean("auto-expenses", it).apply(); revision++ }
            Toggle("显示记账结果与待处理提醒", prefs.getBoolean("result-notifications", true)) { prefs.edit().putBoolean("result-notifications", it).apply(); revision++ }
        }
        Text("广告、优惠券与预授权会过滤；收款、退款、未知格式及疑似重复记录进入待处理。Grab 绑卡消费应对应实际银行卡账户。", style = MaterialTheme.typography.bodySmall)
        if (prefs.getBoolean("capture-error", false)) Text("有通知未能保存，请检查账本后重新核对银行记录。", color = MaterialTheme.colorScheme.error)
    }
}
