package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test
import java.util.UUID

class RelationsTest {
    @Test fun reimbursementRoundingPreservesActualCashAndExactClaim() {
        val bill = expense(39900)
        val original = base().save(bill).save(Claim(bill.id, "Company", 39900))
        val receipt = Entry(kind = EntryKind.REIMBURSEMENT, name = "Company", cents = 40000, account = "tng", related = bill.id, rounding = 100, date = now)
        val book = original.save(receipt)
        assertEquals(50000L, book.balance("tng"))
        assertEquals(0L, book.claimRemaining(book.claims.single()))
        assertThrows(IllegalArgumentException::class.java) { original.save(receipt.copy(rounding = 0)) }
        assertEquals(book, LedgerStore.decode(LedgerStore.encode(book)))
    }
    private val now = System.currentTimeMillis() - 10000
    private fun base() = Ledger(accounts = listOf(Account("bank", "Bank", 100000), Account("tng", "TNG", 10000)), people = listOf(Person("a", "A"), Person("b", "B")))
    private fun expense(total: Long, shares: Map<String, Long> = emptyMap(), payer: String? = null) = Entry(kind = EntryKind.EXPENSE, name = "Meal", cents = total, account = if (payer == null) "bank" else "", date = now, shares = shares, payer = payer)
    @Test fun paidSharedMealRefundCreatesLinkedPayableAndPreservesGrossReceipt() {
        val bill = expense(3000, mapOf("a" to 1000, "b" to 1000))
        var book = base().save(bill)
        for (person in listOf("a", "b")) book = book.save(book.settlementDraft(person, setOf(bill.id), EntryKind.RECEIVE, 1000, "tng", now))
        val refund = book.refundDraft(bill, 3000, "tng", now)
        book = book.save(refund)
        assertEquals(-2000L, book.debts().sumOf { it.cents })
        assertEquals(0L, book.personalNet(bill))
        for (person in listOf("a", "b")) book = book.save(book.settlementDraft(person, setOf(bill.id), EntryKind.RETURN, 1000, "tng", now))
        assertTrue(book.debts().isEmpty())
        assertEquals(2000L, book.entries.filter { it.kind == EntryKind.RECEIVE }.sumOf { it.cents })
        assertEquals(110000L, book.accounts.sumOf { book.balance(it.id) })
        assertEquals(book, LedgerStore.decode(LedgerStore.encode(book)))
    }
    @Test fun refundBeforeOversizedRepaymentRequiresExplicitCreditThenAllowsReturn() {
        val bill = expense(5500, mapOf("a" to 5500))
        var book = base().save(bill)
        book = book.save(book.refundDraft(bill, 1294, "tng", now))
        assertThrows(IllegalArgumentException::class.java) { book.settlementDraft("a", setOf(bill.id), EntryKind.RECEIVE, 5500, "tng", now) }
        val received = book.settlementDraft("a", setOf(bill.id), EntryKind.RECEIVE, 5500, "tng", now, true)
        book = book.save(received)
        assertEquals(listOf(Debt(received.id, "a", -1294)), book.debts())
        val returned = book.settlementDraft("a", setOf(received.id), EntryKind.RETURN, 1294, "tng", now)
        book = book.save(returned)
        assertTrue(book.debts().isEmpty())
        assertThrows(IllegalArgumentException::class.java) { book.deleteEntry(received.id) }
        book = book.deleteEntry(returned.id).deleteEntry(received.id)
        assertEquals(4206L, book.debts().single().cents)
    }
    @Test fun unequalAndPartialNetSettlementsConserveCashForManyAmounts() {
        for (receivable in listOf(1L, 3098L, 12345L)) for (payable in listOf(2L, 4040L, 9999L)) {
            val a = expense(receivable, mapOf("a" to receivable))
            val b = expense(payable, payer = "a")
            val original = base().save(a).save(b)
            val net = receivable - payable
            val payment = original.settlementDraft("a", setOf(a.id, b.id), if (net > 0) EntryKind.RECEIVE else EntryKind.REPAY, kotlin.math.abs(net), "tng", now)
            val book = original.save(payment)
            assertTrue(book.debts().isEmpty())
            assertEquals(original.balance("tng") + net, book.balance("tng"))
            assertEquals(original, book.deleteEntry(payment.id))
        }
    }
    @Test fun offsetOnlyAndPartialCashLeaveCorrectResidual() {
        val a = expense(1000, mapOf("a" to 1000)); val b = expense(1500, payer = "a")
        val original = base().save(a).save(b)
        val offset = original.save(original.settlementDraft("a", setOf(a.id, b.id), EntryKind.OFFSET, 0, "", now))
        assertEquals(-500L, offset.debts().single().cents)
        assertEquals(original.balance("tng"), offset.balance("tng"))
        val partial = original.save(original.settlementDraft("a", setOf(a.id, b.id), EntryKind.REPAY, 200, "tng", now))
        assertEquals(-300L, partial.debts().single().cents)
    }
    @Test fun friendPaidReimbursementDoesNotEraseDebtAndRefundRecipientMatters() {
        val bill = expense(4000, payer = "a")
        val original = base().save(bill)
        var book = original.save(Claim(bill.id, "Company", 4000))
        book = book.save(Entry(kind = EntryKind.REIMBURSEMENT, name = "Company", cents = 4000, account = "bank", related = bill.id, date = now))
        assertEquals(-4000L, book.debts().single().cents)
        assertEquals(0L, book.personalSpending(bill))
        assertThrows(IllegalArgumentException::class.java) { book.save(book.refundDraft(bill, 4000, "tng", now)) }
        assertEquals(-4000L, original.save(original.refundDraft(bill, 4000, "tng", now)).debts().single().cents)
        assertTrue(original.save(original.refundDraft(bill, 4000, "", now, true)).debts().isEmpty())
    }
    @Test fun partialRefundRoundingAlwaysAddsUpAndNeverOverRefunds() {
        for (total in 3L..90L) {
            val bill = expense(total, mapOf("a" to total / 3, "b" to total / 3))
            var book = base().save(bill)
            repeat(total.toInt()) { book = book.save(book.refundDraft(bill, 1, "bank", now)) }
            assertEquals(total, book.refunds(bill.id).sumOf { it.cents })
            assertEquals(0L, book.personalNet(bill))
            assertTrue(book.debts().isEmpty())
            assertThrows(IllegalArgumentException::class.java) { book.refundDraft(bill, 1, "bank", now) }
        }
    }
    @Test fun staleSettlementsAndLinkedEditAreRejectedWithoutMutation() {
        val bill = expense(1000, mapOf("a" to 500)); val original = base().save(bill)
        val draft = original.settlementDraft("a", setOf(bill.id), EntryKind.RECEIVE, 500, "tng", now)
        val book = original.save(draft)
        assertThrows(IllegalStateException::class.java) { book.save(draft.copy(id = UUID.randomUUID().toString())) }
        assertThrows(IllegalArgumentException::class.java) { book.save(bill.copy(cents = 2000)) }
        assertEquals(10500L, book.balance("tng"))
    }
    @Test fun backupsPreserveRelationsAndRejectFractionalMoney() {
        val book = base().save(expense(1234))
        assertEquals(book, LedgerStore.decode(LedgerStore.encode(book)))
        val corrupt = LedgerStore.encode(book).replace("1234", "1234.5")
        assertThrows(IllegalArgumentException::class.java) { LedgerStore.decode(corrupt) }
    }
}
