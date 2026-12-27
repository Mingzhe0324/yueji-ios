import Foundation

/// The days that have something written down: an entry somebody made, a payment made, or a day marked "nothing spent" in an
/// earlier version. What a schedule posts by itself doesn't count. The daily reminder asks only about the other days.
struct WrittenDays: Equatable {
    /// Days with an entry somebody made, or a payment made.
    private(set) var entries: Set<Int>
    /// Days marked "nothing spent".
    private(set) var quiet: Set<Int>

    init(entries: Set<Int> = [], quiet: Set<Int> = []) {
        self.entries = entries
        self.quiet = quiet
    }
    init(ledger: Ledger, zone: TimeZone = .current) {
        var found: Set<Int> = []
        // What a schedule posts by itself says nothing about the day.
        for entry in ledger.expenses where entry.recurringKey == nil { found.insert(DayNumber.of(entry.date, zone: zone)) }
        for entry in ledger.incomes { found.insert(DayNumber.of(entry.date, zone: zone)) }
        for entry in ledger.bankTransfers { found.insert(DayNumber.of(entry.date, zone: zone)) }
        entries = found
        quiet = Set((ledger.quietDays ?? []).compactMap(DayNumber.number))
    }

    func has(_ day: Int) -> Bool { entries.contains(day) || quiet.contains(day) }
    /// The first day there is anything about; nil in a new ledger. Nobody missed a day before it.
    var first: Int? {
        guard let entry = entries.min() else { return quiet.min() }
        return min(entry, quiet.min() ?? entry)
    }
}

extension Ledger {
    func validateQuietDays() throws {
        guard let quietDays else { return }
        guard quietDays.count <= 5_000, quietDays.allSatisfy({ DayNumber.number($0) != nil }) else {
            throw LedgerError.invalid("Invalid days without spending")
        }
    }
}

extension LedgerModel {
    /// Worked out once per ledger change and day.
    var writtenDays: WrittenDays {
        DerivedCache.shared.value("written.days", revision: ledgerRevision) { WrittenDays(ledger: ledger) }
    }
}
