package com.yueji.android.preview

import java.math.BigDecimal
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId
import java.util.UUID

private const val MAX_MONEY = 10_000_000_000L
data class Account(val id: String = UUID.randomUUID().toString(), val name: String, val opening: Long)
data class Person(val id: String = UUID.randomUUID().toString(), val name: String)
data class Claim(val expense: String, val recipient: String, val cents: Long)
data class PurchaseItem(val id: String = UUID.randomUUID().toString(), val name: String, val cents: Long, val category: String)
enum class EntryKind { EXPENSE, INCOME, TRANSFER, LEND, BORROW, RECEIVE, REPAY, RETURN, OFFSET, REFUND, REIMBURSEMENT }
data class Entry(
    val id: String = UUID.randomUUID().toString(), val kind: EntryKind, val name: String,
    val cents: Long, val account: String, val destination: String? = null,
    val date: Long = Instant.now().toEpochMilli(), val outsideBudget: Boolean = false,
    val category: String = "其他", val shares: Map<String, Long> = emptyMap(),
    val payer: String? = null, val person: String? = null, val related: String? = null,
    val applications: Map<String, Long> = emptyMap(), val notice: String? = null, val rounding: Long = 0,
    val otherNotices: List<String> = emptyList(), val items: List<PurchaseItem> = emptyList(), val place: String = "",
    val budgetAllocation: Long = 0, val occurrence: String? = null
)
data class Ledger(val accounts: List<Account> = emptyList(), val entries: List<Entry> = emptyList(),
    val people: List<Person> = emptyList(), val claims: List<Claim> = emptyList(),
    val budget: Long = 0, val notices: List<Notice> = emptyList(),
    val recurring: List<Recurring> = emptyList(), val goals: List<SavingGoal> = emptyList(),
    val monthBudgets: Map<String, Long> = emptyMap(), val categoryBudgets: Map<String, Map<String, Long>> = emptyMap()) {
    fun checked(): Ledger {
        require(accounts.size <= 100 && entries.size <= 50_000) { "记录数量超过限制" }
        require(accounts.map { it.id }.toSet().size == accounts.size) { "账户编号重复" }
        require(entries.map { it.id }.toSet().size == entries.size) { "账目编号重复" }
        require(people.size <= 500 && people.map { it.id }.toSet().size == people.size && people.all { it.id.isNotBlank() && it.name.isNotBlank() && it.name.length <= 80 }) { "分账对象无效" }
        require(budget in 0..MAX_MONEY) { "预算无效" }
        validateBudgets()
        accounts.forEach {
            require(it.id.isNotBlank() && it.name.isNotBlank() && it.name.length <= 80) { "请填写账户名称" }
            require(it.opening in -MAX_MONEY..MAX_MONEY) { "期初余额超出范围" }
        }
        val ids = accounts.map { it.id }.toSet()
        entries.forEach {
            require(if (it.kind == EntryKind.INCOME) it.budgetAllocation in 0..it.cents else it.budgetAllocation == 0L) { "只能把已记录的收入分配到预算，且不能超过收入金额" }
            require(it.place.length <= 1000 && it.items.size <= 100 && it.items.map { item -> item.id }.distinct().size == it.items.size) { "物品或地点内容无效" }
            require(it.items.isEmpty() || (it.kind == EntryKind.EXPENSE && it.items.all { item -> item.id.isNotBlank() && item.name.isNotBlank() && item.name.length <= 200 && item.category.isNotBlank() && item.category.length <= 80 && item.cents in 1..MAX_MONEY } && it.items.sumOf { item -> item.cents } == it.cents)) { "物品金额之和必须等于账目总额" }
            require(it.id.isNotBlank() && it.name.isNotBlank() && it.name.length <= 200) { "请填写账目名称" }
            require(it.cents in (if (it.kind == EntryKind.OFFSET) 0 else 1)..MAX_MONEY && it.date in 0..Instant.now().toEpochMilli()) { "请检查金额和日期" }
            require(it.account in ids || ((it.kind == EntryKind.EXPENSE || it.kind == EntryKind.REFUND) && it.payer != null && it.account.isEmpty()) || (it.kind == EntryKind.OFFSET && it.account.isEmpty())) { "请选择资金账户" }
            if (it.kind == EntryKind.TRANSFER) {
                require(it.destination in ids && it.destination != it.account && !it.outsideBudget) { "请选择不同的转出与转入账户" }
            } else require(it.destination == null && (it.kind == EntryKind.EXPENSE || !it.outsideBudget)) { "账目类型无效" }
        }
        validateRelations()
        validatePlans()
        return this
    }
    fun save(entry: Entry): Ledger {
        val old = entries.find { it.id == entry.id }
        if (old != null && old != entry) require(entries.none { it.related == old.id || old.id in it.applications } && claims.none { it.expense == old.id } && old.notice == null) { "请先撤销关联的退款、收付款或报销，再修改原账目" }
        return copy(entries = if (old == null) entries + entry else entries.map { if (it.id == entry.id) entry else it }).checked()
    }
    fun save(account: Account): Ledger = copy(accounts = accounts.filterNot { it.id == account.id } + account).checked()
    fun deleteEntry(id: String): Ledger {
        require(entries.none { it.id != id && (it.related == id || id in it.applications) } && claims.none { it.expense == id }) { "请先撤销关联记录" }
        return copy(entries = entries.filterNot { it.id == id }, notices = notices.map { if (it.entry == id) it.copy(entry = null, ignored = false) else it }).checked()
    }
    fun deleteAccount(id: String): Ledger {
        require(entries.none { it.account == id || it.destination == id }) { "账户仍有关联账目，请先调整账目" }
        require(recurring.none { it.account == id } && goals.none { it.account == id }) { "请先移除此账户关联的周期账单和储蓄目标" }
        return copy(accounts = accounts.filterNot { it.id == id }).checked()
    }
    fun balance(id: String): Long = accounts.first { it.id == id }.opening + entries.sumOf {
        when {
            it.account == id && it.kind in incomingKinds -> it.cents
            it.account == id -> -it.cents
            it.destination == id -> it.cents
            else -> 0L
        }
    }
    fun monthly(kind: EntryKind, month: YearMonth, budgetOnly: Boolean = false, zone: ZoneId = ZoneId.systemDefault()): Long =
        entries.filter { it.kind == kind && YearMonth.from(Instant.ofEpochMilli(it.date).atZone(zone)) == month && (!budgetOnly || !it.outsideBudget) }.sumOf { if (kind == EntryKind.EXPENSE) personalSpending(it) else it.cents }
}
val incomingKinds = setOf(EntryKind.INCOME, EntryKind.BORROW, EntryKind.RECEIVE, EntryKind.REFUND, EntryKind.REIMBURSEMENT)
val settlementKinds = setOf(EntryKind.RECEIVE, EntryKind.REPAY, EntryKind.RETURN, EntryKind.OFFSET)
fun parseMoney(text: String, allowZero: Boolean = false, allowNegative: Boolean = false): Long {
    val value = text.trim()
    require(Regex(if (allowNegative) "-?\\d{1,9}(\\.\\d{1,2})?" else "\\d{1,9}(\\.\\d{1,2})?").matches(value)) { "请输入最多两位小数的金额" }
    val cents = BigDecimal(value).movePointRight(2).longValueExact()
    require(cents in (if (allowNegative) -MAX_MONEY else if (allowZero) 0 else 1)..MAX_MONEY) { "金额超出范围" }
    return cents
}
