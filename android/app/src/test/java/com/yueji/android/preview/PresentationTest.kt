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
        // Compose packs sRGB into 8-bit channels; compare the same represented colors.
        assertEquals(androidx.compose.ui.graphics.Color(.34f,.30f,.72f), midnight)
        assertEquals(midnight, daylightColor(24.0,0,0))
        assertEquals(daylightColor(23.0,0,0), daylightColor(-1.0,0,0))
        assertEquals(androidx.compose.ui.graphics.Color(.96f,.59f,.43f), daylightColor(6.0,0,0))
        assertEquals(androidx.compose.ui.graphics.Color(.46f,.72f,.78f), daylightColor(12.0,4,0))
    }
}
