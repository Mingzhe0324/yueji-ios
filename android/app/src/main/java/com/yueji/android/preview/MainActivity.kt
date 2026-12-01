package com.yueji.android.preview

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.math.BigDecimal
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val store = LedgerStore(this)
        setContent { MaterialTheme { YueJi(store) } }
    }
}

private fun money(cents: Long) = "RM " + BigDecimal.valueOf(cents, 2).toPlainString()
private fun amount(cents: Long) = BigDecimal.valueOf(cents, 2).toPlainString()
private fun EntryKind.label() = when (this) { EntryKind.EXPENSE -> "支出"; EntryKind.INCOME -> "收入"; EntryKind.TRANSFER -> "账户互转" }

@Composable private fun YueJi(store: LedgerStore) {
    var ledger by remember { mutableStateOf<Ledger?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var accountForm by remember { mutableStateOf(false) }
    var account by remember { mutableStateOf<Account?>(null) }
    var entryForm by remember { mutableStateOf(false) }
    var entry by remember { mutableStateOf<Entry?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(store) {
        try { ledger = withContext(Dispatchers.IO) { store.read() } }
        catch (e: Exception) { error = "账本无法读取，原文件已保留：${e.message}" }
    }
    fun change(transform: (Ledger) -> Ledger) {
        if (busy || ledger == null) return
        busy = true
        scope.launch {
            try {
                val next = transform(ledger!!)
                withContext(Dispatchers.IO) { store.write(next) }
                ledger = next; accountForm = false; entryForm = false
            } catch (e: Exception) { error = e.message ?: "保存失败，请重试" }
            finally { busy = false }
        }
    }
    Scaffold(bottomBar = {
        NavigationBar { listOf("概览", "账本", "账户").forEachIndexed { i, title ->
            NavigationBarItem(selected = tab == i, onClick = { tab = i }, icon = { Text(listOf("◉", "≡", "▣")[i]) }, label = { Text(title) })
        } }
    }) { padding ->
        Column(Modifier.padding(padding).padding(horizontal = 20.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Spacer(Modifier.height(12.dp))
            Text(listOf("月记", "账本", "账户")[tab], style = MaterialTheme.typography.headlineLarge)
            val data = ledger
            if (data == null) Text(if (error == null) "正在读取账本…" else "未能打开账本，请重新启动后重试。")
            else {
                if (tab == 0) {
                    Text("Android 本地预览版", style = MaterialTheme.typography.labelLarge)
                    Text("总余额", style = MaterialTheme.typography.titleMedium)
                    Text(money(data.accounts.sumOf { data.balance(it.id) }), style = MaterialTheme.typography.headlineLarge)
                    val month = YearMonth.now()
                    Text("本月收入  ${money(data.monthly(EntryKind.INCOME, month))}")
                    Text("本月支出  ${money(data.monthly(EntryKind.EXPENSE, month))}")
                    Text("计入预算的支出  ${money(data.monthly(EntryKind.EXPENSE, month, true))}")
                    Text("先添加账户，再记第一笔账。此预览支持手动收支和账户互转；分账、退款关联、通知自动记账及 iPhone 同步尚未开放。", style = MaterialTheme.typography.bodyMedium)
                }
                Button(enabled = !busy, onClick = {
                    if (tab == 2 || data.accounts.isEmpty()) { account = null; accountForm = true }
                    else { entry = null; entryForm = true }
                }) { Text(if (tab == 2 || data.accounts.isEmpty()) "添加账户" else "记一笔") }
                if (tab == 2) data.accounts.forEach { item ->
                    Card(onClick = { account = item; accountForm = true }, modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(20.dp)) { Text(item.name, style = MaterialTheme.typography.titleMedium); Text(money(data.balance(item.id))) }
                    }
                } else {
                    val rows = data.entries.sortedByDescending { it.date }.let { if (tab == 0) it.take(5) else it }
                    if (rows.isEmpty()) Text("还没有账目")
                    rows.groupBy { Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault()).toLocalDate() }.forEach { (date, entries) ->
                        Text(date.format(DateTimeFormatter.ofPattern("yyyy年M月d日 EEEE", Locale.SIMPLIFIED_CHINESE)), style = MaterialTheme.typography.labelLarge)
                        entries.forEach { item ->
                            Card(onClick = { entry = item; entryForm = true }, modifier = Modifier.fillMaxWidth()) {
                                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text(item.name, style = MaterialTheme.typography.titleMedium)
                                    Text("${item.kind.label()}  ${money(item.cents)}")
                                    val source = data.accounts.first { it.id == item.account }.name
                                    Text(if (item.destination == null) source else "$source → ${data.accounts.first { it.id == item.destination }.name}")
                                    if (item.outsideBudget) Text("不计入预算", style = MaterialTheme.typography.labelMedium)
                                }
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(20.dp))
        }
    }
    if (accountForm) AccountEditor(account, busy, { accountForm = false }, { a -> change { it.save(a) } }, { a -> change { it.deleteAccount(a.id) } })
    if (entryForm && ledger != null) EntryEditor(entry, ledger!!.accounts, busy, { entryForm = false }, { e -> change { it.save(e) } }, { e -> change { it.deleteEntry(e.id) } })
    error?.let { message -> AlertDialog(onDismissRequest = { error = null }, title = { Text("无法完成") }, text = { Text(message) }, confirmButton = { TextButton(onClick = { error = null }) { Text("知道了") } }) }
}

@Composable private fun AccountEditor(original: Account?, busy: Boolean, close: () -> Unit, save: (Account) -> Unit, delete: (Account) -> Unit) {
    var name by remember { mutableStateOf(original?.name ?: "") }
    var opening by remember { mutableStateOf(amount(original?.opening ?: 0)) }
    var error by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf(false) }
    AlertDialog(onDismissRequest = { if (!busy) close() }, title = { Text(if (original == null) "添加账户" else "编辑账户") }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(name, { name = it }, label = { Text("账户名称") }, singleLine = true)
            OutlinedTextField(opening, { opening = it }, label = { Text("期初余额（RM）") }, singleLine = true)
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            if (original != null) TextButton(enabled = !busy, onClick = { deleting = true }) { Text("删除账户") }
        }
    }, confirmButton = { TextButton(enabled = !busy, onClick = {
        try { save(Account(original?.id ?: java.util.UUID.randomUUID().toString(), name.trim(), parseMoney(opening, true, true))) }
        catch (e: Exception) { error = e.message }
    }) { Text("保存") } }, dismissButton = { TextButton(enabled = !busy, onClick = close) { Text("取消") } })
    if (deleting && original != null) AlertDialog(onDismissRequest = { deleting = false }, title = { Text("删除这个账户？") }, text = { Text("有关联账目的账户无法删除。") }, confirmButton = { TextButton(enabled = !busy, onClick = { deleting = false; delete(original) }) { Text("删除") } }, dismissButton = { TextButton(onClick = { deleting = false }) { Text("取消") } })
}

@Composable private fun Choice(label: String, value: String, options: List<Pair<String, String>>, select: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(onClick = { expanded = true }) { Text("$label：${options.firstOrNull { it.first == value }?.second ?: "请选择"}") }
        DropdownMenu(expanded, { expanded = false }) { options.forEach { (id, title) -> DropdownMenuItem(text = { Text(title) }, onClick = { select(id); expanded = false }) } }
    }
}

@Composable private fun EntryEditor(original: Entry?, accounts: List<Account>, busy: Boolean, close: () -> Unit, save: (Entry) -> Unit, delete: (Entry) -> Unit) {
    var kind by remember { mutableStateOf(original?.kind ?: EntryKind.EXPENSE) }
    var name by remember { mutableStateOf(original?.name ?: "") }
    var cents by remember { mutableStateOf(original?.let { amount(it.cents) } ?: "") }
    var source by remember { mutableStateOf(original?.account ?: accounts.first().id) }
    var destination by remember { mutableStateOf(original?.destination ?: accounts.firstOrNull { it.id != source }?.id ?: "") }
    var outside by remember { mutableStateOf(original?.outsideBudget ?: false) }
    var date by remember { mutableStateOf(Instant.ofEpochMilli(original?.date ?: System.currentTimeMillis()).atZone(ZoneId.systemDefault()).toLocalDate().toString()) }
    var error by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf(false) }
    AlertDialog(onDismissRequest = { if (!busy) close() }, title = { Text(if (original == null) "记一笔" else "编辑账目") }, text = {
        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Choice("类型", kind.name, EntryKind.entries.map { it.name to it.label() }) { kind = EntryKind.valueOf(it) }
            OutlinedTextField(name, { name = it }, label = { Text("名称") }, singleLine = true)
            OutlinedTextField(cents, { cents = it }, label = { Text("金额（RM）") }, singleLine = true)
            Choice(if (kind == EntryKind.TRANSFER) "转出账户" else "账户", source, accounts.map { it.id to it.name }) { source = it }
            if (kind == EntryKind.TRANSFER) Choice("转入账户", destination, accounts.filter { it.id != source }.map { it.id to it.name }) { destination = it }
            OutlinedTextField(date, { date = it }, label = { Text("日期（yyyy-MM-dd）") }, singleLine = true)
            if (kind == EntryKind.EXPENSE) Row { Checkbox(outside, { outside = it }); Text("不计入预算") }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            if (original != null) TextButton(enabled = !busy, onClick = { deleting = true }) { Text("删除账目") }
        }
    }, confirmButton = { TextButton(enabled = !busy, onClick = {
        try {
            val day = LocalDate.parse(date)
            require(!day.isAfter(LocalDate.now())) { "不能记录未来日期" }
            val timestamp = if (original != null && day == Instant.ofEpochMilli(original.date).atZone(ZoneId.systemDefault()).toLocalDate()) original.date else day.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
            save(Entry(original?.id ?: java.util.UUID.randomUUID().toString(), kind, name.trim(), parseMoney(cents), source, if (kind == EntryKind.TRANSFER) destination else null, timestamp, kind == EntryKind.EXPENSE && outside))
        } catch (e: Exception) { error = e.message ?: "请检查输入" }
    }) { Text("保存") } }, dismissButton = { TextButton(enabled = !busy, onClick = close) { Text("取消") } })
    if (deleting && original != null) AlertDialog(onDismissRequest = { deleting = false }, title = { Text("删除这笔账目？") }, text = { Text("相关账户余额会同步恢复。") }, confirmButton = { TextButton(enabled = !busy, onClick = { deleting = false; delete(original) }) { Text("删除") } }, dismissButton = { TextButton(onClick = { deleting = false }) { Text("取消") } })
}
