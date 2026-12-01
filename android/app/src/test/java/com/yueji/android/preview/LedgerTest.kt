package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test
import java.time.YearMonth

class LedgerTest {
    @Test fun itemReportsSumToPersonalSpendingWithoutCountingParentTwice() {
        val e = Entry(kind = EntryKind.EXPENSE, name = "Groceries", cents = 1000, account = "bank", shares = mapOf("p" to 333),
            items = listOf(PurchaseItem(name = "Food", cents = 600, category = "餐饮"), PurchaseItem(name = "Other", cents = 400, category = "购物")))
        val book = base.copy(people = listOf(Person("p", "Person"))).save(e)
        assertEquals(667L, book.categories(YearMonth.now()).values.sum())
        assertEquals(667L, book.monthly(EntryKind.EXPENSE, YearMonth.now()))
        assertThrows(IllegalArgumentException::class.java) { book.save(e.copy(items = e.items.take(1))) }
    }
    private val base = Ledger(listOf(Account("bank", "Bank", 10000), Account("tng", "TNG", 500)))
    @Test fun transferUpdatesBothAccountsAndPreservesTotal() {
        val entry = Entry(kind = EntryKind.TRANSFER, name = "充值", cents = 1999, account = "bank", destination = "tng")
        val result = base.save(entry)
        assertEquals(8001L, result.balance("bank"))
        assertEquals(2499L, result.balance("tng"))
        assertEquals(10500L, result.accounts.sumOf { result.balance(it.id) })
        assertEquals(0L, result.monthly(EntryKind.EXPENSE, YearMonth.now()))
        assertEquals(base, result.deleteEntry(entry.id))
    }
    @Test fun excludedExpenseStillDebitsAccountAndEditReplacesOriginal() {
        val entry = Entry(kind = EntryKind.EXPENSE, name = "旅行", cents = 1294, account = "bank", outsideBudget = true)
        val result = base.save(entry).save(entry.copy(cents = 1000))
        assertEquals(9000L, result.balance("bank"))
        assertEquals(1000L, result.monthly(EntryKind.EXPENSE, YearMonth.now()))
        assertEquals(0L, result.monthly(EntryKind.EXPENSE, YearMonth.now(), true))
        assertEquals(1, result.entries.size)
    }
    @Test fun invalidTransfersAndLinkedAccountDeletionDoNotMutateLedger() {
        val transfer = Entry(kind = EntryKind.TRANSFER, name = "转账", cents = 100, account = "bank", destination = "bank")
        assertThrows(IllegalArgumentException::class.java) { base.save(transfer) }
        val valid = base.save(transfer.copy(destination = "tng"))
        assertThrows(IllegalArgumentException::class.java) { valid.deleteAccount("tng") }
        assertEquals(10000L, base.balance("bank"))
        assertEquals(600L, valid.balance("tng"))
    }
    @Test fun moneyIsExactAndRejectsAmbiguousInputs() {
        assertEquals(1294L, parseMoney("12.94"))
        assertEquals(4206L, parseMoney("55") - parseMoney("12.94"))
        assertEquals(-199L, parseMoney("-1.99", true, true))
        listOf("1.999", "1e2", "NaN", "", "0", "-1", "1,000").forEach { input ->
            assertThrows(IllegalArgumentException::class.java) { parseMoney(input) }
        }
    }
}
