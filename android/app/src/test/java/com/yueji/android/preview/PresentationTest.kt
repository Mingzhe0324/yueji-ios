package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test

class PresentationTest {
    @Test fun cashFeedbackFollowsActualCashRatherThanExpenseOrDebtLabels() {
        fun entry(kind: EntryKind) = Entry(kind = kind, name = "Test", cents = 1234, account = "bank")
        listOf(EntryKind.INCOME, EntryKind.RECEIVE, EntryKind.BORROW, EntryKind.REFUND, EntryKind.REIMBURSEMENT).forEach {
            assertEquals(CashFeedback.INCOMING, entry(it).feedbackDirection())
        }
        listOf(EntryKind.EXPENSE, EntryKind.LEND, EntryKind.REPAY, EntryKind.RETURN).forEach {
            assertEquals(CashFeedback.OUTGOING, entry(it).feedbackDirection())
        }
        listOf(EntryKind.TRANSFER, EntryKind.OFFSET).forEach { assertEquals(CashFeedback.NEUTRAL, entry(it).feedbackDirection()) }
        assertEquals(CashFeedback.NEUTRAL, entry(EntryKind.EXPENSE).copy(account = "", payer = "payer").feedbackDirection())
        assertEquals(CashFeedback.NEUTRAL, entry(EntryKind.REFUND).copy(account = "").feedbackDirection())
    }
    @Test fun daylightMatchesIosAnchorsAndWrapsWithoutMidnightJump() {
        val midnight = daylightColor(0.0,0,0)
        assertEquals(.34f, midnight.red, .001f)
        assertEquals(.30f, midnight.green, .001f)
        assertEquals(.72f, midnight.blue, .001f)
        assertEquals(midnight, daylightColor(24.0,0,0))
        assertEquals(daylightColor(23.0,0,0), daylightColor(-1.0,0,0))
        assertEquals(.96f, daylightColor(6.0,0,0).red, .001f)
        assertEquals(.46f, daylightColor(12.0,4,0).red, .001f)
    }
}
