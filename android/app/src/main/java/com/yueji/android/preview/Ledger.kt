package com.yueji.android.preview

import java.math.BigDecimal
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId
import java.util.UUID

private const val MAX_MONEY = 10_000_000_000L
data class Account(val id: String = UUID.randomUUID().toString(), val name: String, val opening: Long)
enum class EntryKind { EXPENSE, INCOME, TRANSFER }
data class Entry(
    val id: String = UUID.randomUUID().toString(), val kind: EntryKind, val name: String,
    val cents: Long, val account: String, val destination: String? = null,
    val date: Long = Instant.now().toEpochMilli(), val outsideBudget: Boolean = false
)
data class Ledger(val accounts: List<Account> = emptyList(), val entries: List<Entry> = emptyList()) {
    fun checked(): Ledger {
        require(accounts.size <= 100 && entries.size <= 50_000) { "记录数量超过限制" }
        require(accounts.map { it.id }.toSet().size == accounts.size) { "账户编号重复" }
        require(entries.map { it.id }.toSet().size == entries.size) { "账目编号重复" }
        accounts.forEach {
            require(it.id.isNotBlank() && it.name.isNotBlank() && it.name.length <= 80) { "请填写账户名称" }
            require(it.opening in -MAX_MONEY..MAX_MONEY) { "期初余额超出范围" }
        }
        val ids = accounts.map { it.id }.toSet()
        entries.forEach {
            require(it.id.isNotBlank() && it.name.isNotBlank() && it.name.length <= 200) { "请填写账目名称" }
            require(it.cents in 1..MAX_MONEY && it.date in 0..Instant.now().toEpochMilli()) { "请检查金额和日期" }
            require(it.account in ids) { "请选择资金账户" }
            if (it.kind == EntryKind.TRANSFER) {
                require(it.destination in ids && it.destination != it.account && !it.outsideBudget) { "请选择不同的转出与转入账户" }
            } else require(it.destination == null && (it.kind == EntryKind.EXPENSE || !it.outsideBudget)) { "账目类型无效" }
        }
        return this
    }
    fun save(entry: Entry): Ledger = copy(entries = entries.filterNot { it.id == entry.id } + entry).checked()
    fun save(account: Account): Ledger = copy(accounts = accounts.filterNot { it.id == account.id } + account).checked()
    fun deleteEntry(id: String): Ledger = copy(entries = entries.filterNot { it.id == id }).checked()
    fun deleteAccount(id: String): Ledger {
        require(entries.none { it.account == id || it.destination == id }) { "账户仍有关联账目，请先调整账目" }
        return copy(accounts = accounts.filterNot { it.id == id }).checked()
    }
    fun balance(id: String): Long = accounts.first { it.id == id }.opening + entries.sumOf {
        when {
            it.account == id && it.kind == EntryKind.INCOME -> it.cents
            it.account == id -> -it.cents
            it.destination == id -> it.cents
            else -> 0L
        }
    }
    fun monthly(kind: EntryKind, month: YearMonth, budgetOnly: Boolean = false, zone: ZoneId = ZoneId.systemDefault()): Long =
        entries.filter { it.kind == kind && YearMonth.from(Instant.ofEpochMilli(it.date).atZone(zone)) == month && (!budgetOnly || !it.outsideBudget) }.sumOf { it.cents }
}
fun parseMoney(text: String, allowZero: Boolean = false, allowNegative: Boolean = false): Long {
    val value = text.trim()
    require(Regex(if (allowNegative) "-?\\d{1,9}(\\.\\d{1,2})?" else "\\d{1,9}(\\.\\d{1,2})?").matches(value)) { "请输入最多两位小数的金额" }
    val cents = BigDecimal(value).movePointRight(2).longValueExact()
    require(cents in (if (allowNegative) -MAX_MONEY else if (allowZero) 0 else 1)..MAX_MONEY) { "金额超出范围" }
    return cents
}
