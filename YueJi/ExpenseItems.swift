import Foundation
import CryptoKit

struct CategoryAllocation: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var category: String
    var cents: Int
}

struct ExpenseItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var cents: Int
    var category: String
    var quantity: Int? = nil // Missing in old records means one, without rewriting their amounts.
    var ownership: ItemOwnership? = nil // Missing preserves the original whole-transaction split.
    var count: Int { quantity ?? 1 }
    var unitCents: Int { cents / max(1, count) }
    var personalGross: Int { ownership.map { cents - $0.friendAmounts(cents: cents).reduce(0, +) } ?? cents }
    func friendGross(_ name: String) -> Int {
        guard let ownership, let index = ownership.friends.firstIndex(where: { friendKey($0) == friendKey(name) }) else { return 0 }
        return ownership.friendAmounts(cents: cents)[index]
    }
}

struct ItemOwnership: Codable, Equatable {
    var includesMe: Bool
    var friends: [String]
    var label: String {
        let names = (includesMe ? [tr("我", "Me", "Saya")] : []) + friends
        return names.isEmpty ? tr("未选择", "Not selected", "Belum dipilih") : names.joined(separator: tr("、", ", ", ", "))
    }
    func friendAmounts(cents: Int) -> [Int] { equalShares(total: cents, count: friends.count, includeMe: includesMe) }
    func validate() throws {
        guard includesMe || !friends.isEmpty, friends.count <= 100,
              friends.allSatisfy({ !friendKey($0).isEmpty && $0.count <= 200 }),
              Set(friends.map(friendKey)).count == friends.count else {
            throw reviewError("请选择物品归属，朋友姓名不能重复。", "Choose who the item belongs to, with distinct friend names.", "Pilih pemilik item dengan nama rakan yang berbeza.")
        }
    }
}

struct ExpenseItemPreview: Equatable {
    let names: String
    let remaining: Int
    var moreLabel: String { tr("另有 \(remaining) 件", LocalizedPhrase("+\(remaining) more"), "+\(remaining) lagi") }
}

struct RepaymentPurchasePreview: Equatable {
    let names: String
    let remaining: Int
    var label: String {
        names + (remaining > 0 ? tr(" · 另 \(remaining) 笔", LocalizedPhrase(" · +\(remaining) more"), " · +\(remaining) lagi") : "")
    }
    static func make(_ entries: [Expense]) -> RepaymentPurchasePreview? {
        var seen = Set<String>()
        let purchases = entries.filter { seen.insert($0.id).inserted }
        guard !purchases.isEmpty else { return nil }
        let names = purchases.prefix(2).map { entry -> String in
            let description = (entry.entryDescription ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let detail: String? = !description.isEmpty ? description : entry.itemPreview.map { $0.names + ($0.remaining > 0 ? " · " + $0.moreLabel : "") }
            guard let detail, detail != entry.displayName else { return entry.displayName }
            let merchant = entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            return merchant.isEmpty ? detail : merchant + " · " + detail
        }.joined(separator: "； ")
        return RepaymentPurchasePreview(names: names, remaining: max(0, purchases.count - 2))
    }
}

extension Expense {
    /// Only actual saved purchase names belong in the row, never inferred categories.
    var itemPreview: ExpenseItemPreview? {
        let names = (items ?? []).map { $0.name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
            .filter { !$0.isEmpty }
        guard !names.isEmpty else { return nil }
        return ExpenseItemPreview(names: names.prefix(2).joined(separator: " · "), remaining: max(0, names.count - 2))
    }
    var hasLegacyCategorySplits: Bool { !(categoryAllocations ?? []).isEmpty }

    /// Preserve order and capacities so proportional shares/refunds keep every cent.
    /// Legacy splits did not store purchase names; retain each category as its name.
    func migratingLegacyCategorySplits() throws -> Expense {
        guard hasLegacyCategorySplits else { return self }
        try validateLegacyCategorySplits()
        guard (items ?? []).isEmpty else {
            throw reviewError("旧分类拆分与物品明细不能同时存在。", "Legacy category splits and items cannot coexist.", "Pecahan kategori lama dan item tidak boleh wujud serentak.")
        }
        let parts = categoryAllocations ?? []
        var reservedIDs = Set(parts.filter { $0.id.count <= 200 }.map(\.id))
        var copy = self
        copy.items = parts.enumerated().map { index, part in
            var itemID = part.id
            // Older allocation IDs had no length cap. Preserve ordinary IDs and
            // derive stable, collision-free item IDs for oversized legacy inputs.
            if itemID.count > 200 {
                let digest = SHA256.hash(data: Data(itemID.utf8)).map { String(format: "%02x", $0) }.joined()
                itemID = "legacy-\(index)-" + digest
                while reservedIDs.contains(itemID) { itemID += "_" }
                reservedIDs.insert(itemID)
            }
            return ExpenseItem(id: itemID, name: part.category, cents: part.cents, category: part.category)
        }
        copy.categoryAllocations = nil
        try copy.validateItems()
        return copy
    }

    func validateLegacyCategorySplits(allowedCategories: [String]? = nil) throws {
        guard let parts = categoryAllocations, !parts.isEmpty else { return }
        guard (2...20).contains(parts.count), Set(parts.map(\.id)).count == parts.count,
              Set(parts.map(\.category)).count == parts.count,
              parts.allSatisfy({ !$0.id.isEmpty && !$0.category.isEmpty && $0.category.count <= 200
                  && (allowedCategories?.contains($0.category) ?? true) && $0.cents > 0 && $0.cents <= 10_000_000_000 }),
              parts.reduce(0, { $0 + $1.cents }) == cents else {
            throw LedgerError.invalid("分类金额合计必须等于付款 MYR 总额，分类不能重复。")
        }
    }

    var allocatedCategories: [CategoryAllocation] {
        if let items, !items.isEmpty {
            return chargedItems.map { CategoryAllocation(id: $0.id, category: $0.category, cents: $0.cents) }
        }
        if let parts = categoryAllocations, !parts.isEmpty { return parts }
        return [CategoryAllocation(id: "single", category: category, cents: cents)]
    }
    var categorySummary: String {
        var seen = Set<String>()
        return allocatedCategories.filter { seen.insert($0.category).inserted }.map { categoryLabel($0.category) }.joined(separator: " / ")
    }
    var personalItemAmounts: [String: Int] {
        guard let items, !items.isEmpty else { return [:] }
        let byItem = usesItemOwnership
        let amounts = (try? allocateRefund(personal, capacities: chargedItems.map { byItem ? $0.personalGross : $0.cents })) ?? Array(repeating: 0, count: items.count)
        return Dictionary(uniqueKeysWithValues: zip(items, amounts).map { ($0.0.id, $0.1) })
    }
    func validateItems(allowedCategories: [String]? = nil) throws {
        guard let items, !items.isEmpty else { return }
        guard items.count <= 100, Set(items.map(\.id)).count == items.count,
              (categoryAllocations ?? []).isEmpty,
              items.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 200 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 200
                  && !$0.category.isEmpty && $0.category.count <= 200 && (allowedCategories?.contains($0.category) ?? true)
                  && (1...999).contains($0.count) && $0.cents % $0.count == 0
                  && $0.cents > 0 && $0.cents <= 10_000_000_000 }),
              items.reduce(0, { $0 + $1.cents }) == itemSubtotalCents else {
            throw reviewError("请填写每件物品的名称、正数金额和分类；物品合计必须等于税前小计（未填税费时为交易总额）。", "Enter a name, positive amount and category for each item. Items must equal the subtotal, or the payment total when no charges are entered.", "Isi nama, amaun positif dan kategori setiap item. Jumlah item mesti sama dengan subtotal, atau jumlah bayaran tanpa caj.")
        }
        if usesItemOwnership {
            guard items.allSatisfy({ $0.ownership != nil }) else {
                throw reviewError("请为每件物品选择归属，或全部沿用整笔分账。", "Assign every item, or keep the whole-transaction split for all items.", "Tetapkan pemilik setiap item atau gunakan pembahagian transaksi untuk semua item.")
            }
            for item in items { try item.ownership?.validate() }
            let expected = itemFriendTotals
            guard shares.allSatisfy({ $0.cents == expected[friendKey($0.name), default: 0] }),
                  expected.allSatisfy({ key, amount in shares.contains { friendKey($0.name) == key && $0.cents == amount } }) else {
                throw reviewError("物品归属与分账金额不一致，请重新编辑物品。", "Item ownership and shares do not match. Edit the items again.", "Pemilikan item dan bahagian tidak sepadan. Edit item semula.")
            }
        }
    }
    /// Allocate net spending within the selected person's item capacities; legacy entries retain proportional splits.
    func categoryDistribution(total: Int, friend: String? = nil) -> [String: Int] {
        let parts = allocatedCategories
        guard total >= 0, total <= cents, !parts.isEmpty else { return [:] }
        let capacities = usesItemOwnership ? chargedItems.map { item in friend.map { item.friendGross($0) } ?? item.personalGross } : parts.map(\.cents)
        let amounts = (try? allocateRefund(total, capacities: capacities)) ?? Array(repeating: 0, count: parts.count)
        var result: [String: Int] = [:]
        for (part, amount) in zip(parts, amounts) { result[part.category, default: 0] += amount }
        return result
    }
    func personalAmount(category name: String) -> Int { categoryDistribution(total: personalSpending)[name] ?? 0 }
    /// My spending on it, or only the part in a category when one is named.
    func personalSpending(in category: String) -> Int { category.isEmpty ? personalSpending : personalAmount(category: category) }
    func hasCategory(_ name: String) -> Bool { allocatedCategories.contains { $0.category == name } }
}

extension Ledger {
    func validateBookkeeping() throws {
        try validateReceiptParts()
        for notice in tngNotices {
            if let id = notice.expectedRefundExpenseID {
                guard expenses.contains(where: { $0.id == id }), notice.kind == "incoming",
                      (notice.status == "pending" && notice.balanceHeldForReview == true && notice.resolution == nil)
                        || (notice.resolution == "refund" && notice.relatedRecordID == id) else { throw LedgerError.invalid("Pending refund link changed") }
            }
        }
        for e in expenses {
            try e.validateCharges()
            try e.validateItems(allowedCategories: categoryNames)
            try e.validateReimbursement()
            guard (e.note?.count ?? 0) <= 2000, (e.tags?.count ?? 0) <= 20, (e.renewalOf?.count ?? 0) <= 300,
                  (e.tags ?? []).allSatisfy({ !friendKey($0).isEmpty && $0.count <= 40 }),
                  Set((e.tags ?? []).map(friendKey)).count == (e.tags?.count ?? 0) else { throw LedgerError.invalid("备注或标签无效。") }
            try e.validateLegacyCategorySplits(allowedCategories: categoryNames)
        }
    }
}

extension Expense {
    var usesItemOwnership: Bool { (items ?? []).contains { $0.ownership != nil } }
    var itemFriendTotals: [String: Int] {
        var result: [String: Int] = [:]
        for item in chargedItems {
            guard let owner = item.ownership else { continue }
            for (name, amount) in zip(owner.friends, owner.friendAmounts(cents: item.cents)) {
                result[friendKey(name), default: 0] += amount
            }
        }
        return result
    }
    func applyingItemOwnership() throws -> Expense {
        guard usesItemOwnership else { return self }
        guard let items, items.count <= 100, items.allSatisfy({ $0.cents > 0 && $0.cents <= 10_000_000_000 }) else {
            throw reviewError("请检查物品数量和金额。", "Check item count and amounts.", "Semak bilangan dan amaun item.")
        }
        var copy = self
        var names: [String] = []
        for item in items {
            guard let owner = item.ownership else {
                throw reviewError("请为每件物品选择归属。", "Choose ownership for every item.", "Pilih pemilik bagi setiap item.")
            }
            try owner.validate()
            for name in owner.friends where !names.contains(where: { friendKey($0) == friendKey(name) }) { names.append(name) }
        }
        if let payer = paidByFriend {
            guard names.allSatisfy({ friendKey($0) == friendKey(payer) }) else {
                throw reviewError("朋友付款的账目只能分给自己和付款人。", "Friend-paid purchases can only be split between you and the payer.", "Belanja dibayar rakan hanya boleh dibahagi antara anda dan pembayar.")
            }
            names = [payer]
        }
        let totals = itemFriendTotals
        // Keep IDs and repayment/refund history, including zero-value old shares.
        copy.shares = shares.map { share in var next = share; next.cents = totals[friendKey(share.name), default: 0]; return next }
        for name in names where !copy.shares.contains(where: { friendKey($0.name) == friendKey(name) }) {
            copy.shares.append(Share(name: name, cents: totals[friendKey(name), default: 0]))
        }
        if let payer = paidByFriend { copy.shares = copy.shares.filter { friendKey($0.name) == friendKey(payer) } }
        return copy
    }
    /// Item edits retain the purchase identity, source metadata, legacy notes and debt history.
    func replacingItems(_ newItems: [ExpenseItem], allowedCategories: [String]) throws -> Expense {
        var copy = self
        copy.items = newItems.isEmpty ? nil : newItems
        copy.categoryAllocations = nil
        if copy.items != items, let first = newItems.first { copy.category = first.category }
        if usesItemOwnership || copy.usesItemOwnership {
            let previous = items ?? []
            let allocationChanged = previous.count != newItems.count || zip(previous, newItems).contains { old, new in
                old.id != new.id || old.cents != new.cents || old.ownership != new.ownership
            }
            if allocationChanged && (refunded > 0 || shares.contains { !$0.repayments.isEmpty || !($0.returns ?? []).isEmpty }) {
                throw reviewError("请先撤销已有退款或还款，再修改物品分账。", "Undo refunds or repayments before changing item splits.", "Batalkan pulangan atau bayaran balik sebelum menukar pembahagian item.")
            }
        }
        copy = try copy.applyingItemOwnership()
        try copy.validateItems(allowedCategories: allowedCategories)
        return copy
    }
}
