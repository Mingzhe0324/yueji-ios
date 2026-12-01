package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test
import java.time.*

class PlansTest {
    private val base = Ledger(accounts = listOf(Account("bank", "Bank", 10000)))
    @Test fun monthlyAnchorSurvivesFebruaryAndLeapYear() {
        val template = Recurring(name = "Rent", cents = 100, account = "bank", kind = EntryKind.EXPENSE, start = "2024-01-31")
        val dates = base.save(template).due(LocalDate.parse("2024-04-30")).map { it.date.toString() }
        assertEquals(listOf("2024-01-31", "2024-02-29", "2024-03-31", "2024-04-30"), dates)
    }
    @Test fun occurrenceCannotBePostedTwiceAndUndoRestoresDue() {
        val template = Recurring(name = "Bill", cents = 100, account = "bank", kind = EntryKind.EXPENSE, start = LocalDate.now().toString())
        val original = base.save(template); val due = original.due().single()
        val posted = original.postDue(due)
        assertEquals(9900L, posted.balance("bank")); assertTrue(posted.due().isEmpty())
        assertThrows(IllegalArgumentException::class.java) { posted.postDue(due) }
        assertEquals(original, posted.deleteEntry(posted.entries.single().id))
        assertEquals(posted, LedgerStore.decode(LedgerStore.encode(posted)))
    }
    @Test fun knownPaymentMustBeLinkedInsteadOfPostedAgain() {
        val template = Recurring(name = "Rent", cents = 1234, account = "bank", kind = EntryKind.EXPENSE, start = LocalDate.now().toString())
        val entry = Entry(name = "Landlord", cents = 1234, account = "bank", kind = EntryKind.EXPENSE)
        val book = base.save(template).save(entry); val due = book.due().single()
        assertThrows(IllegalArgumentException::class.java) { book.postDue(due) }
        val linked = book.linkDue(due, entry.id)
        assertTrue(linked.due().isEmpty()); assertEquals(book.balance("bank"), linked.balance("bank"))
    }
    @Test fun allocationsBelongToIncomeMonthAndNeverDoubleCount() {
        val income = Entry(kind = EntryKind.INCOME, name = "Salary", cents = 50000, account = "bank", budgetAllocation = 20000)
        val book = base.copy(budget = 10000).save(income).save(income)
        assertEquals(30000L, book.effectiveBudget(YearMonth.now()))
        assertEquals(10000L, book.effectiveBudget(YearMonth.now().minusMonths(1)))
        assertEquals(10000L, book.deleteEntry(income.id).effectiveBudget(YearMonth.now()))
        assertThrows(IllegalArgumentException::class.java) { base.save(income.copy(budgetAllocation = 50001)) }
        assertThrows(IllegalArgumentException::class.java) { base.save(income.copy(kind = EntryKind.BORROW)) }
    }
    @Test fun goalUsesExistingAccountWithoutInventingTransfers() {
        val goal = SavingGoal(name = "Travel", target = 20000, account = "bank")
        val book = base.save(goal)
        assertEquals(base.balance("bank"), book.balance("bank")); assertTrue(book.entries.isEmpty())
        assertThrows(IllegalArgumentException::class.java) { book.save(SavingGoal(name = "Other", target = 10000, account = "bank")) }
        assertThrows(IllegalArgumentException::class.java) { book.deleteAccount("bank") }
        assertEquals(book, LedgerStore.decode(LedgerStore.encode(book)))
    }
}
