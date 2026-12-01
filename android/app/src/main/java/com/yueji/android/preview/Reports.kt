package com.yueji.android.preview

import java.time.*

fun Ledger.categories(month: YearMonth, budgetOnly: Boolean = false): Map<String, Long> {
    val totals = mutableMapOf<String, Long>()
    entries.filter { it.kind == EntryKind.EXPENSE && (!budgetOnly || !it.outsideBudget) && YearMonth.from(Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault())) == month }.forEach { e ->
        val spending = personalSpending(e)
        val categories = if (e.items.isEmpty()) mapOf(e.category to spending) else prorate(spending, e.items.groupBy { it.category }.mapValues { (_, items) -> items.sumOf { it.cents } })
        categories.forEach { (category, cents) -> totals[category] = (totals[category] ?: 0) + cents }
    }
    return totals.filterValues { it > 0 }.toList().sortedByDescending { it.second }.toMap()
}

fun Ledger.csv(): String {
    fun field(value: String): String {
        // Spreadsheet formula injection prevention for user-controlled names.
        val safe = if (value.firstOrNull() in listOf('=', '+', '-', '@', '\t', '\r')) "'" + value else value
        return "\"" + safe.replace("\"", "\"\"") + "\""
    }
    return "id,date,type,name,amount_MYR,account,destination,personal_spending_MYR,outside_budget,related_id\r\n" + entries.joinToString("\r\n") { e ->
        listOf(e.id, Instant.ofEpochMilli(e.date).toString(), e.kind.name, e.name, java.math.BigDecimal.valueOf(e.cents, 2).toPlainString(), accounts.find { it.id == e.account }?.name.orEmpty(), accounts.find { it.id == e.destination }?.name.orEmpty(), if (e.kind == EntryKind.EXPENSE) java.math.BigDecimal.valueOf(personalSpending(e), 2).toPlainString() else "", e.outsideBudget.toString(), e.related.orEmpty()).joinToString(",") { field(it) }
    }
}
