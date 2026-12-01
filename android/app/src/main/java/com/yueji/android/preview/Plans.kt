package com.yueji.android.preview

import java.time.*
import java.util.UUID

enum class RepeatEvery { WEEK, MONTH, YEAR }
data class Recurring(val id: String = UUID.randomUUID().toString(), val name: String, val cents: Long,
    val account: String, val kind: EntryKind, val start: String, val every: RepeatEvery = RepeatEvery.MONTH, val enabled: Boolean = true)
data class SavingGoal(val id: String = UUID.randomUUID().toString(), val name: String, val target: Long, val account: String)
data class Due(val template: Recurring, val date: LocalDate) { val key: String get() = "${template.id}:$date" }

fun Ledger.validatePlans() {
    require(recurring.size <= 100 && recurring.map { it.id }.distinct().size == recurring.size) { "周期账单数量或编号无效" }
    recurring.forEach {
        require(it.id.isNotBlank() && it.id.length <= 100 && it.name.isNotBlank() && it.name.length <= 200 && it.cents in 1..10_000_000_000L && accounts.any { a -> a.id == it.account } && it.kind in setOf(EntryKind.EXPENSE, EntryKind.INCOME)) { "周期账单无效" }
        val start = LocalDate.parse(it.start)
        require(start.year in 2000..2100) { "请检查开始日期" }
    }
    require(goals.size <= 100 && goals.map { it.id }.distinct().size == goals.size && goals.map { it.account }.distinct().size == goals.size) { "每个储蓄账户只能关联一个目标，避免重复计算" }
    goals.forEach { require(it.name.isNotBlank() && it.name.length <= 100 && it.target in 1..10_000_000_000L && accounts.any { a -> a.id == it.account }) { "储蓄目标无效" } }
    val keys = entries.mapNotNull { it.occurrence }
    require(keys.distinct().size == keys.size && keys.all { it.length <= 150 }) { "同一期账单不能重复记账" }
}
fun Ledger.effectiveBudget(month: YearMonth): Long = (monthBudgets[month.toString()] ?: budget) + entries.filter { it.kind == EntryKind.INCOME && YearMonth.from(Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault())) == month }.sumOf { it.budgetAllocation }

fun Ledger.due(today: LocalDate = LocalDate.now()): List<Due> {
    val posted = entries.mapNotNull { it.occurrence }.toSet()
    return recurring.filter { it.enabled }.flatMap { template ->
        val start = LocalDate.parse(template.start)
        val rows = mutableListOf<Due>()
        var index = 0L
        while (true) {
            val date = when (template.every) { RepeatEvery.WEEK -> start.plusWeeks(index); RepeatEvery.MONTH -> start.plusMonths(index); RepeatEvery.YEAR -> start.plusYears(index) }
            if (date > today) break
            val item = Due(template, date)
            if (item.key !in posted) rows += item
            index++
        }
        rows
    }.sortedBy { it.date }
}
fun Ledger.postDue(expected: Due, allowSimilar: Boolean = false): Ledger {
    require(recurring.any { it == expected.template && it.enabled } && due().any { it.key == expected.key }) { "本期已记录或计划已改变" }
    require(allowSimilar || dueMatches(expected).isEmpty()) { "已有相似账目，请关联已有记录，避免重复扣款" }
    val template = expected.template
    return save(Entry(kind = template.kind, name = template.name, cents = template.cents, account = template.account,
        date = expected.date.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli(), occurrence = expected.key))
}
fun Ledger.dueMatches(due: Due): List<Entry> = entries.filter {
    it.kind == due.template.kind && it.account == due.template.account && it.cents == due.template.cents && it.occurrence == null &&
        Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault()).toLocalDate() == due.date
}
fun Ledger.linkDue(expected: Due, entryID: String): Ledger {
    require(recurring.any { it == expected.template && it.enabled } && due().any { it.key == expected.key }) { "本期已记录或计划已改变" }
    val entry = dueMatches(expected).firstOrNull { it.id == entryID } ?: error("账目不匹配")
    return copy(entries = entries.map { if (it.id == entry.id) it.copy(occurrence = expected.key) else it }).checked()
}
fun Ledger.save(template: Recurring): Ledger = copy(recurring = recurring.filterNot { it.id == template.id } + template).checked()
fun Ledger.save(goal: SavingGoal): Ledger = copy(goals = goals.filterNot { it.id == goal.id } + goal).checked()
