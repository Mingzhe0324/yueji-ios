package com.yueji.android.preview

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Before
import org.junit.Rule
import org.junit.Test

class BookkeepingUiTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    @Before fun reset() { LedgerStore(context).replace(Ledger()); compose.waitForIdle() }

    @Test fun accountEntrySaveAndReopenUsesPersistentData() {
        compose.onNodeWithText("添加第一个账户").performClick()
        compose.onNodeWithText("账户名称").performTextInput("TNG")
        compose.onNodeWithText("期初余额（RM）").performTextReplacement("100.00")
        compose.onNodeWithText("确认保存").performClick()
        compose.waitUntil(10000) { compose.onAllNodesWithText("记一笔").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("记一笔").performClick()
        compose.onNodeWithText("名称").performTextInput("Lunch")
        compose.onNodeWithText("实际金额（RM）").performTextInput("12.34")
        compose.onNodeWithText("确认保存").performClick()
        compose.waitUntil(10000) { compose.onAllNodesWithText("RM 87.66").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("RM 87.66").assertIsDisplayed()
        org.junit.Assert.assertEquals(8766L, LedgerStore(context).read().balance(LedgerStore(context).read().accounts.single().id))
    }

    @Test fun refundToPersonHasVisibleSaveButtonAndUpdatesAccountOnce() {
        val timestamp = System.currentTimeMillis() - 10000
        val bill = Entry(kind = EntryKind.EXPENSE, name = "Shared lunch", cents = 2000, account = "tng", date = timestamp, shares = mapOf("a" to 1000))
        var data = Ledger(accounts = listOf(Account("tng", "TNG", 10000)), people = listOf(Person("a", "Alex"))).save(bill)
        data = data.save(data.settlementDraft("a", setOf(bill.id), EntryKind.RECEIVE, 1000, "tng", timestamp))
        data = data.save(data.refundDraft(bill, 2000, "tng", timestamp))
        LedgerStore(context).replace(data)
        compose.waitForIdle()
        compose.onNodeWithText("分账").performClick()
        compose.onNodeWithText("Alex").performClick()
        compose.onNodeWithText("退钱给对方").performClick()
        compose.onNodeWithText("实际金额（RM）").performTextInput("10.00")
        compose.onNodeWithText("确认保存").assertIsDisplayed().performClick()
        compose.waitUntil(10000) { LedgerStore(context).read().debts().isEmpty() }
        org.junit.Assert.assertEquals(10000L, LedgerStore(context).read().balance("tng"))
        org.junit.Assert.assertEquals(1, LedgerStore(context).read().entries.count { it.kind == EntryKind.RETURN })
    }
}
