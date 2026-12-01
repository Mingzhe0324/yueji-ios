package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test
import java.time.*

class BudgetsTest {
    private val month = YearMonth.of(2026, 11)
    private val date = month.atDay(10).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
    private val base = Ledger(accounts = listOf(Account("bank", "Bank", 100000)), budget = 10000)

    @Test fun monthlyOverrideDoesNotChangeOtherMonthsAndIncomeRemainsAdditive() {
        val book = base.saveBudgets(month, 10000, 20000, mapOf("Food" to 5000))
            .save(Entry(kind = EntryKind.INCOME, name = "Salary", cents = 30000, account = "bank", date = date, budgetAllocation = 4000))
        assertEquals(24000L, book.effectiveBudget(month))
        assertEquals(10000L, book.effectiveBudget(month.plusMonths(1)))
        assertEquals(4000L, book.saveBudgets(month, 10000, 0, emptyMap()).effectiveBudget(month))
        assertEquals(14000L, book.saveBudgets(month, 10000, null, emptyMap()).effectiveBudget(month))
        assertEquals(book, LedgerStore.decode(LedgerStore.encode(book)))
    }

    @Test fun categoryBudgetExcludesOutsideBudgetButReportAndCashRetainIt() {
        val expense = Entry(kind = EntryKind.EXPENSE, name = "Food", cents = 3000, account = "bank", date = date, category = "Food")
        val book = base.save(expense).save(expense.copy(id = "excluded", cents = 7000, outsideBudget = true))
        assertEquals(3000L, book.categories(month, true)["Food"])
        assertEquals(10000L, book.categories(month)["Food"])
        assertEquals(90000L, book.balance("bank"))
    }

    @Test fun malformedLimitsAreRejectedAndOlderBackupsKeepDefaultBudget() {
        assertThrows(java.time.format.DateTimeParseException::class.java) { base.copy(monthBudgets = mapOf("2026-13" to 10)).checked() }
        assertThrows(IllegalArgumentException::class.java) { base.saveBudgets(month, 100, 200, mapOf("Food" to -1)) }
        val json = org.json.JSONObject(LedgerStore.encode(base))
        json.put("format", "yueji-android-preview-3"); json.remove("monthBudgets"); json.remove("categoryBudgets")
        assertEquals(base, LedgerStore.decode(json.toString()))
    }
}
