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
    @Before fun reset() { appearancePreferences(context).edit().clear().commit(); LedgerStore(context).replace(Ledger()); compose.waitForIdle() }

    @Test fun hidingOverviewAmountsRemovesThemFromAccessibilityWithoutChangingLedger() {
        val ledger = Ledger(accounts = listOf(Account("bank", "Bank", 54321)))
        LedgerStore(context).replace(ledger)
        compose.waitUntil(10000) { compose.onAllNodesWithText("RM 543.21").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("隐藏金额").performClick()
        compose.onNodeWithText("RM 543.21").assertDoesNotExist()
        compose.onNodeWithText("显示金额").performClick()
        compose.onNodeWithText("RM 543.21").assertIsDisplayed()
        org.junit.Assert.assertEquals(ledger, LedgerStore(context).read())
    }

    @Test fun nativeRecordingActionStaysUniqueAndWorksWithoutAnimations() {
        appearancePreferences(context).edit().putBoolean("animations", false).commit()
        LedgerStore(context).replace(Ledger(accounts = listOf(Account("bank", "Bank", 10000))))
        compose.waitUntil(10000) { compose.onAllNodesWithText("记一笔").fetchSemanticsNodes().size == 1 }
        compose.onNodeWithText("账本").performClick()
        compose.onAllNodesWithText("记一笔").assertCountEquals(1)
        compose.onNodeWithText("记一笔").performClick()
        compose.onNodeWithText("确认保存").assertIsDisplayed()
        compose.onNodeWithContentDescription("返回").performClick()
        compose.onNodeWithText("记一笔").assertIsDisplayed()
        org.junit.Assert.assertTrue(LedgerStore(context).read().entries.isEmpty())
    }

    @Test fun resultNotificationUsesCashChannelAndDoesNotExposeBankMessage() {
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS").use {
                android.os.ParcelFileDescriptor.AutoCloseInputStream(it).readBytes()
            }
        }
        val manager = context.getSystemService(android.app.NotificationManager::class.java)
        manager.cancelAll()
        val notice = Notice("result-test", "bank", "Private merchant", "Private bank body", System.currentTimeMillis(), cents = 100)
        val entry = Entry(kind = EntryKind.EXPENSE, name = "Private merchant", cents = 100, account = "bank")
        try {
            ResultNotifications.post(context, notice, entry)
            ResultNotifications.post(context, notice, entry)
            compose.waitUntil(10000) { manager.activeNotifications.size == 1 }
            val saved = manager.activeNotifications.single().notification
            org.junit.Assert.assertEquals("yueji.outgoing.v1", saved.channelId)
            org.junit.Assert.assertEquals("已自动记账", saved.extras.getString(android.app.Notification.EXTRA_TITLE))
            org.junit.Assert.assertFalse(saved.extras.toString().contains("Private"))
            org.junit.Assert.assertEquals("android.resource://${context.packageName}/raw/yueji_outgoing", manager.getNotificationChannel(saved.channelId).sound.toString())
        } finally { manager.cancelAll() }
    }

    @Test fun notificationAndUiWritersUseOneAtomicLedger() {
        LedgerStore(context).replace(Ledger(accounts = listOf(Account("tng", "TNG", 0))))
        val pool = java.util.concurrent.Executors.newFixedThreadPool(4)
        try {
            val tasks = (1..20).map { index -> pool.submit {
                val store = LedgerStore(context)
                store.change { it.save(Entry(kind = EntryKind.INCOME, name = "Receipt $index", cents = 100, account = "tng")) }
                store.read().checked()
            } }
            tasks.forEach { it.get(20, java.util.concurrent.TimeUnit.SECONDS) }
            val result = LedgerStore(context).read()
            org.junit.Assert.assertEquals(20, result.entries.size)
            org.junit.Assert.assertEquals(2000L, result.balance("tng"))
        } finally { pool.shutdownNow() }
    }

    @Test fun restoringValidBackupPreservesDamagedOriginal() {
        val file = java.io.File(context.filesDir, "android-preview-ledger.json")
        file.writeText("damaged-original")
        org.junit.Assert.assertThrows(Exception::class.java) { LedgerStore(context).read() }
        LedgerStore(context).replace(Ledger(accounts = listOf(Account("bank", "Bank", 500))))
        org.junit.Assert.assertEquals("damaged-original", java.io.File(context.filesDir, "before-restore.json").readText())
        org.junit.Assert.assertEquals(500L, LedgerStore(context).read().balance("bank"))
    }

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
