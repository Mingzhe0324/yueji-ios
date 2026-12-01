package com.yueji.android.preview

import org.junit.Assert.*
import org.junit.Test

class NoticeTest {
    @Test fun campaignsHoldsAndFailuresNeverPost() {
        listOf("Anda telah menerima RM10 dalam bentuk baucar.", "RM41.88 is currently on hold", "Win RM100 now", "You paid RM50 but payment failed", "Payment of RM10 is not successful", "RM10 voucher", "OTP 123456 for RM30").forEach { assertNull(it, parseNotice("TNG", it)) }
    }
    @Test fun grabChargeAndRefundRemainDistinct() {
        assertEquals(ParsedNotice(2545, EntryKind.EXPENSE, true), parseNotice("Grab", "Your Visa 5785 has been charged RM25.45 for booking A-123."))
        assertEquals(ParsedNotice(2545, EntryKind.REFUND, false), parseNotice("Successful Refund!", "We've reviewed your GrabFood report and issued you a refund of MYR 25.45."))
        assertNull(parseNotice("Your issue has been resolved", "Thanks for contacting us"))
    }
    @Test fun replayAndCrossSourceDuplicateDoNotDoubleDebitAndIgnoredNoticeStaysOutOfLedger() {
        val book = Ledger(accounts = listOf(Account("bank", "Bank", 10000)))
        val notice = Notice("1", "Grab", "Grab", "Your Visa 5785 has been charged MYR 41.88 for booking X.", System.currentTimeMillis() - 1000, account = "bank")
        val first = book.ingest(notice, true)
        assertEquals(5812L, first.balance("bank"))
        assertEquals(first, first.ingest(notice, true))
        val duplicate = first.ingest(notice.copy(id = "2", source = "Bank"), true)
        assertEquals(1, duplicate.entries.size)
        assertTrue(duplicate.notices.last().duplicate)
        val ignored = duplicate.ignoreNotice("2")
        assertEquals(first.balance("bank"), ignored.balance("bank"))
        assertTrue(ignored.notices.last().ignored)
        assertEquals(ignored, LedgerStore.decode(LedgerStore.encode(ignored)))
    }
}
