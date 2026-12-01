package com.yueji.android.preview

import kotlin.math.abs

data class Debt(val bill: String, val person: String, val cents: Long)

fun Ledger.refunds(expense: String) = entries.filter { it.kind == EntryKind.REFUND && it.related == expense }
fun Ledger.personalNet(e: Entry): Long = e.cents - e.shares.values.sum() - refunds(e.id).sumOf { it.cents - it.shares.values.sum() }
fun Ledger.personalSpending(e: Entry): Long = personalNet(e) - (claims.find { it.expense == e.id }?.cents ?: 0)
fun Ledger.claimRemaining(c: Claim) = c.cents - entries.filter { it.kind == EntryKind.REIMBURSEMENT && it.related == c.expense }.sumOf { it.cents - it.rounding }
fun Ledger.debts(): List<Debt> {
    val balances = linkedMapOf<Pair<String, String>, Long>()
    fun add(bill: String, person: String, amount: Long) { val key = bill to person; balances[key] = (balances[key] ?: 0) + amount }
    entries.forEach { e ->
        require(e.applications.values.all { it in -10_000_000_000L..10_000_000_000L }) { "结算金额超出范围" }
        when (e.kind) {
            EntryKind.EXPENSE -> if (e.payer == null) e.shares.forEach { (p, c) -> add(e.id, p, c) } else add(e.id, e.payer, -(e.cents - e.shares.values.sum()))
            EntryKind.LEND -> add(e.id, e.person!!, e.cents)
            EntryKind.BORROW -> add(e.id, e.person!!, -e.cents)
            EntryKind.REFUND -> {
                val parent = entries.first { it.id == e.related }
                if (parent.payer == null) e.shares.forEach { (p, c) -> add(parent.id, p, -c) }
                else add(parent.id, parent.payer, if (e.payer != null) e.cents - e.shares.values.sum() else -e.shares.values.sum())
            }
            in settlementKinds -> e.applications.forEach { (bill, delta) -> add(bill, e.person!!, delta) }
            else -> Unit
        }
    }
    return balances.map { Debt(it.key.first, it.key.second, it.value) }.filter { it.cents != 0L }
}

/** Replay entries in commit order. Dates are presentation data, not a way to rewrite an earlier settlement. */
fun Ledger.validateRelations() {
    val peopleIDs = people.map { it.id }.toSet()
    val prior = mutableListOf<Entry>()
    entries.forEach { e ->
        require(e.category.isNotBlank() && e.category.length <= 80) { "分类无效" }
        require(e.applications.values.all { it in -10_000_000_000L..10_000_000_000L }) { "结算金额超出范围" }
        require(if (e.kind == EntryKind.REIMBURSEMENT) e.rounding in 0 until e.cents else e.rounding == 0L) { "尾差金额无效" }
        require(e.shares.all { (p, c) -> p in peopleIDs && c > 0 && c <= e.cents } && e.shares.values.sum() <= e.cents) { "分账金额不能超过总额" }
        require(e.payer == null || e.payer in peopleIDs) { "付款对象不存在" }
        require(e.person == null || e.person in peopleIDs) { "分账对象不存在" }
        if (e.kind !in setOf(EntryKind.EXPENSE, EntryKind.REFUND)) require(e.shares.isEmpty() && e.payer == null) { "记录不支持分摊" }
        if (e.kind !in settlementKinds) require(e.applications.isEmpty()) { "无效的结算关联" }
        if (e.kind !in setOf(EntryKind.REFUND, EntryKind.REIMBURSEMENT)) require(e.related == null) { "无效的原账目关联" }
        if (e.kind !in settlementKinds + setOf(EntryKind.LEND, EntryKind.BORROW)) require(e.person == null) { "无效的交易对象" }
        if (e.kind == EntryKind.EXPENSE && e.payer != null) require(e.account.isEmpty() && e.shares.keys.all { it == e.payer }) { "他人代付时，仅填写付款人的自用份额，其余是我承担的费用" }
        if (e.kind in setOf(EntryKind.LEND, EntryKind.BORROW)) require(e.person != null) { "请选择借款对象" }
        if (e.kind == EntryKind.REFUND) {
            val parent = prior.find { it.id == e.related && it.kind == EntryKind.EXPENSE } ?: error("请选择原消费账目")
            require(e.date >= dayStart(parent.date)) { "退款日期不能早于原消费" }
            val previous = prior.filter { it.kind == EntryKind.REFUND && it.related == parent.id }
            require(e.cents + previous.sumOf { it.cents } <= parent.cents) { "退款超过原消费金额" }
            require(e.shares.all { (p, c) -> c + previous.sumOf { it.shares[p] ?: 0 } <= (parent.shares[p] ?: 0) }) { "对象退款超过其原分摊份额" }
            require(e.cents - e.shares.values.sum() + previous.sumOf { it.cents - it.shares.values.sum() } <= parent.cents - parent.shares.values.sum()) { "我的退款超过原份额" }
            require(e.payer == null || (e.payer == parent.payer && e.account.isEmpty())) { "退款收款人无效" }
        }
        if (e.kind in settlementKinds) {
            require(e.person != null && e.applications.isNotEmpty()) { "请选择关联账目" }
            val before = copy(entries = prior.toList()).debts().filter { it.person == e.person }.associate { it.bill to it.cents }
            e.applications.forEach { (bill, delta) ->
                require(delta != 0L) { "结算分配不能为空" }
                if (bill == e.id) require(e.kind == EntryKind.RECEIVE && delta < 0 && abs(delta) <= e.cents) { "只有多收的还款可以留作待退余额" }
                else {
                    val owing = before[bill] ?: error("所选账目已结清，请重新选择")
                    val source = prior.first { it.id == bill }
                    require(e.date >= dayStart(source.date)) { "收付款日期不能早于关联账目" }
                    require((owing > 0 && delta < 0 || owing < 0 && delta > 0) && abs(delta) <= abs(owing)) { "所选欠款已改变，请重新选择" }
                }
            }
            val expected = when (e.kind) { EntryKind.RECEIVE -> -e.cents; EntryKind.OFFSET -> 0L; else -> e.cents }
            require(e.applications.values.sum() == expected && (e.kind != EntryKind.OFFSET || e.cents == 0L)) { "结算方向或金额不匹配" }
        }
        if (e.kind == EntryKind.REIMBURSEMENT) {
            val claim = claims.find { it.expense == e.related } ?: error("请先设置报销")
            require(e.date >= dayStart(prior.first { it.id == claim.expense }.date)) { "报销日期不能早于原账目" }
        }
        prior.add(e)
    }
    require(claims.map { it.expense }.toSet().size == claims.size) { "报销重复" }
    claims.forEach { c ->
        val expense = entries.find { it.id == c.expense && it.kind == EntryKind.EXPENSE } ?: error("报销原账目不存在")
        require(c.recipient.isNotBlank() && c.recipient.length <= 80 && c.cents > 0 && c.cents <= personalNet(expense)) { "报销不能超过我承担的净费用；有商家退款时请先调整报销" }
        require(claimRemaining(c) >= 0) { "报销到账超过申请金额" }
    }
    require(notices.size <= 5000 && notices.map { it.id }.distinct().size == notices.size) { "通知数量或编号无效" }
    val linkedNotices = entries.flatMap { listOfNotNull(it.notice) + it.otherNotices }
    require(linkedNotices.distinct().size == linkedNotices.size) { "同一通知不能重复记账" }
    entries.forEach { e ->
        require(e.otherNotices.isEmpty() || (e.kind == EntryKind.TRANSFER && e.otherNotices.size <= 1 && e.notice != null)) { "通知关联数量无效" }
        (listOfNotNull(e.notice) + e.otherNotices).forEach { id -> require(notices.any { it.id == id && it.entry == e.id && !it.ignored }) { "通知与账目关联不一致" } }
    }
    notices.forEach { n ->
        require(n.id.isNotBlank() && n.id.length <= 200 && n.source.length <= 300 && n.title.length <= 500 && n.body.length <= 10000 && n.date in 0..System.currentTimeMillis()) { "通知内容无效" }
        require(n.cents == null || n.cents in 1..10_000_000_000L) { "通知金额无效" }
        require(n.entry == null || entries.any { it.id == n.entry && it.cents == n.cents && (it.notice == n.id || n.id in it.otherNotices) }) { "通知关联账目不存在或金额不一致" }
    }
}

fun dayStart(timestamp: Long): Long = java.time.Instant.ofEpochMilli(timestamp).atZone(java.time.ZoneId.systemDefault()).toLocalDate().atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()

fun Ledger.save(person: Person): Ledger = copy(people = people.filterNot { it.id == person.id } + person).checked()
fun Ledger.save(claim: Claim): Ledger = copy(claims = claims.filterNot { it.expense == claim.expense } + claim).checked()

/** Exact sen allocation, with stable largest-remainder tie breaking. */
fun prorate(total: Long, weights: Map<String, Long>): Map<String, Long> {
    require(total >= 0 && weights.values.all { it >= 0 })
    val sum = weights.values.sum()
    require(sum > 0 && total <= sum)
    val values = weights.mapValues { total.toBigInteger().multiply(it.value.toBigInteger()).divide(sum.toBigInteger()).toLong() }.toMutableMap()
    val remainder = total - values.values.sum()
    weights.entries.sortedWith(compareByDescending<Map.Entry<String, Long>> { total.toBigInteger().multiply(it.value.toBigInteger()).remainder(sum.toBigInteger()) }.thenBy { it.key }).take(remainder.toInt()).forEach { values[it.key] = values.getValue(it.key) + 1 }
    return values.filterValues { it > 0 }
}

fun Ledger.refundDraft(parent: Entry, cents: Long, account: String, date: Long, toPayer: Boolean = false): Entry {
    val previous = refunds(parent.id)
    val weights = parent.shares.mapValues { (p, c) -> c - previous.sumOf { it.shares[p] ?: 0 } }.toMutableMap()
    weights["@self"] = personalNet(parent)
    val parts = prorate(cents, weights)
    return Entry(kind = EntryKind.REFUND, name = "退款 · ${parent.name}", cents = cents, account = if (toPayer) "" else account,
        date = date, shares = parts.filterKeys { it != "@self" }, payer = if (toPayer) parent.payer else null, related = parent.id)
}

fun Ledger.settlementDraft(person: String, selected: Set<String>, kind: EntryKind, cents: Long, account: String, date: Long, allowCredit: Boolean = false): Entry {
    require(kind in settlementKinds)
    val items = debts().filter { it.person == person && it.bill in selected }
    require((items.isNotEmpty() || (kind == EntryKind.RECEIVE && allowCredit)) && items.size == selected.size) { "请选择未结清账目" }
    val positive = items.filter { it.cents > 0 }; val negative = items.filter { it.cents < 0 }
    val offset = minOf(positive.sumOf { it.cents }, negative.sumOf { -it.cents })
    val incoming = kind == EntryKind.RECEIVE
    val net = items.sumOf { it.cents }
    require(kind == EntryKind.OFFSET || if (incoming) net >= 0 else net < 0) { "请核对收付款方向" }
    require(kind != EntryKind.OFFSET || cents == 0L)
    require(kind == EntryKind.OFFSET || cents <= abs(net) || (incoming && allowCredit)) { "金额超过所选欠款。若包含多付金额，请明确保留待退余额" }
    val result = Entry(kind = kind, name = when (kind) { EntryKind.RECEIVE -> "收到还款"; EntryKind.RETURN -> "退钱给对方"; EntryKind.OFFSET -> "双方抵扣"; else -> "还款／净结算" }, cents = cents, account = if (kind == EntryKind.OFFSET) "" else account, date = date, person = person)
    val allocations = linkedMapOf<String, Long>()
    fun apply(rows: List<Debt>, amount: Long, sign: Long) { var remaining = amount; rows.forEach { d -> val part = minOf(remaining, abs(d.cents)); if (part > 0) allocations[d.bill] = part * sign; remaining -= part } }
    apply(positive, offset + if (incoming) minOf(cents, maxOf(net, 0)) else 0, -1)
    apply(negative, offset + if (!incoming && kind != EntryKind.OFFSET) cents else 0, 1)
    if (incoming && cents > net) allocations[result.id] = -(cents - net)
    return result.copy(applications = allocations)
}
