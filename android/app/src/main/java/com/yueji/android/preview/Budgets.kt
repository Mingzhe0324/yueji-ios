package com.yueji.android.preview

import java.time.YearMonth

fun Ledger.validateBudgets() {
    require(monthBudgets.size <= 1200 && categoryBudgets.size <= 1200) { "预算月份过多" }
    (monthBudgets.keys + categoryBudgets.keys).forEach {
        val month = YearMonth.parse(it)
        require(month.year in 2000..2100 && month.toString() == it) { "预算月份无效" }
    }
    require(monthBudgets.values.all { it in 0..10_000_000_000L }) { "月预算无效" }
    categoryBudgets.values.forEach { limits ->
        require(limits.size <= 100 && limits.all { (name, cents) -> name.isNotBlank() && name.length <= 100 && cents in 1..10_000_000_000L }) { "分类预算无效" }
    }
}

/** Null restores the default. Zero explicitly sets this month's base budget to zero. */
fun Ledger.saveBudgets(month: YearMonth, default: Long, override: Long?, limits: Map<String, Long>): Ledger =
    copy(budget = default,
        monthBudgets = (monthBudgets - month.toString()) + (override?.let { mapOf(month.toString() to it) } ?: emptyMap()),
        categoryBudgets = (categoryBudgets - month.toString()) + if (limits.isEmpty()) emptyMap() else mapOf(month.toString() to limits)
    ).checked()
