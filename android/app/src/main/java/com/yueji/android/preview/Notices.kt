package com.yueji.android.preview

data class Notice(val id: String, val source: String, val title: String, val body: String, val date: Long,
    val cents: Long? = null, val kind: EntryKind? = null, val account: String? = null,
    val entry: String? = null, val ignored: Boolean = false, val duplicate: Boolean = false)

data class ParsedNotice(val cents: Long, val kind: EntryKind?, val confident: Boolean)

/** Conservative local rules: amounts alone never establish that a transaction happened. */
fun parseNotice(title: String, body: String): ParsedNotice? {
    val text = "$title\n$body"
    if (text.length > 10000) return null
    fun has(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE).containsMatchIn(text)
    if (has("\\b(voucher|baucar|promo(?:tion)?|discount|win|lucky|reward points|cashback offer|up to|dalam bentuk|on hold|pending|declined|failed|unsuccessful|will be charged|verification|OTP|not charged|not successful|not paid)\\b|优惠|广告|抽奖|验证码|预授权|处理中|未成功")) return null
    val amounts = Regex("(?:MYR|RM)\\s*([0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)(?![0-9]|\\.[0-9])", RegexOption.IGNORE_CASE).findAll(text).mapNotNull { runCatching { parseMoney(it.groupValues[1].replace(",", "")) }.getOrNull() }.distinct().toList()
    if (amounts.size != 1) return null
    val cents = amounts.single()
    if (has("\\b(?:issued you a refund|successfully refunded|refund (?:of|successful|received)|successful refund)\\b|退款成功|退款到账")) return ParsedNotice(cents, EntryKind.REFUND, false)
    if (has("\\b(?:has been charged|payment (?:of .+ )?(?:successful|completed)|you (?:have )?paid|you made an? .+payment|successfully paid)\\b|付款成功|支付成功")) return ParsedNotice(cents, EntryKind.EXPENSE, true)
    if (has("\\b(?:you (?:have )?received|received (?:MYR|RM)|credited|telah menerima)\\b|收到转账|已入账")) return ParsedNotice(cents, EntryKind.RECEIVE, false)
    if (has("\\b(?:transferred|sent (?:MYR|RM)|transfer successful|debited)\\b|转账成功|转出成功")) return ParsedNotice(cents, null, false)
    // A money-bearing unknown notice can be reviewed but is never posted automatically.
    return ParsedNotice(cents, null, false)
}

fun Ledger.ingest(notice: Notice, autoExpense: Boolean): Ledger {
    if (notices.any { it.id == notice.id }) return this
    val parsed = parseNotice(notice.title, notice.body) ?: return this
    val duplicate = entries.any { it.cents == parsed.cents && kotlin.math.abs(it.date - notice.date) < 300_000 } || notices.any { !it.ignored && it.cents == parsed.cents && kotlin.math.abs(it.date - notice.date) < 300_000 }
    val n = notice.copy(cents = parsed.cents, kind = parsed.kind, duplicate = duplicate)
    val next = copy(notices = notices + n)
    return if (autoExpense && parsed.confident && !duplicate && accounts.any { it.id == notice.account }) {
        next.confirmNotice(n.id, Entry(kind = EntryKind.EXPENSE, name = n.title.ifBlank { n.source }.take(200), cents = parsed.cents, account = n.account!!, date = n.date))
    } else next.checked()
}

fun Ledger.confirmNotice(id: String, entry: Entry): Ledger {
    val notice = notices.firstOrNull { it.id == id } ?: error("通知已不存在")
    require(notice.entry == null && !notice.ignored) { "这笔通知已经处理" }
    require(entry.notice == null && entries.none { it.id == entry.id } && entry.cents == notice.cents) { "通知金额与账目不一致" }
    val linked = entry.copy(notice = id)
    return copy(entries = entries + linked, notices = notices.map { if (it.id == id) it.copy(entry = linked.id) else it }).checked()
}

fun Ledger.ignoreNotice(id: String): Ledger {
    require(notices.none { it.id == id && it.entry != null }) { "已记账通知请先撤销账目" }
    return copy(notices = notices.map { if (it.id == id) it.copy(ignored = true) else it }).checked()
}

fun Ledger.linkTransferNotice(noticeID: String, transferID: String): Ledger {
    val notice = notices.first { it.id == noticeID }
    val transfer = entries.first { it.id == transferID }
    require(notice.entry == null && !notice.ignored && transfer.kind == EntryKind.TRANSFER && transfer.otherNotices.isEmpty()) { "通知已经处理或转账已有双方通知" }
    require(notice.cents == transfer.cents && notice.account in listOf(transfer.account, transfer.destination)) { "账户或金额不匹配" }
    require(kotlin.math.abs(dayStart(notice.date) - dayStart(transfer.date)) <= 86_400_000) { "通知日期不匹配" }
    if (notice.kind == EntryKind.RECEIVE) require(notice.account == transfer.destination) { "收款通知应关联转入账户" }
    val linked = if (transfer.notice == null) transfer.copy(notice = notice.id) else transfer.copy(otherNotices = listOf(notice.id))
    return copy(entries = entries.map { if (it.id == linked.id) linked else it }, notices = notices.map { if (it.id == notice.id) it.copy(entry = linked.id) else it }).checked()
}
