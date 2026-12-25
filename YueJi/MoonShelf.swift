import SwiftUI

/// The months as moons, each as full as its month is written down, on the night behind the days in a row. The first ones
/// fill an album that also has a place for each month still to come. A tap goes to that month's path, where a missing day
/// can still be filled in.

/// How much of one month is written down.
struct ShelfMonth: Identifiable, Equatable {
    /// Its first day, and how many it has.
    let first: Int
    let count: Int
    let written: Int
    /// It is still to come.
    let ahead: Bool
    var id: Int { first }
    var light: Double { count > 0 ? Double(written) / Double(count) : 0 }
    var full: Bool { count > 0 && written == count }

    /// A year of them, the oldest first: from the first month with a day written down, and once there are more than fit, the
    /// last ones up to today's.
    static func shelf(_ days: WrittenDays, today: Int, places: Int = 12) -> [ShelfMonth] {
        func index(_ day: Int) -> Int {
            let parts = DayNumber.parts(day)
            return parts.year * 12 + parts.month - 1
        }
        func start(_ month: Int) -> Int { DayNumber.of(year: month / 12, month: month % 12 + 1, day: 1) }
        let now: Int = index(today)
        let began: Int = days.entries.union(days.quiet).filter { $0 <= today }.min().map(index) ?? now
        let from: Int = max(began, now - places + 1)
        return (from..<(from + places)).map { month in
            let first: Int = start(month), next: Int = start(month + 1)
            let written: Int = month > now ? 0 : (first..<next).filter { days.star($0, today: today).earned }.count
            return ShelfMonth(first: first, count: next - first, written: written, ahead: month > now)
        }
    }
}

struct MoonShelf: View {
    let months: [ShelfMonth]
    /// Whether the moons have waxed to where they are, all of them together.
    let waxed: Bool
    let open: (ShelfMonth) -> Void
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    private static let size: CGFloat = 58
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4)
    }
    var body: some View {
        let _ = uiLocale.identifier
        VStack(spacing: 20) {
            VStack(spacing: 3) {
                Text(tr("你的月亮", "Your moons", "Bulan-bulan anda")).font(.headline).foregroundStyle(Color.white)
                Text(tr("一天都没漏，就是满月。", "A moon is full when no day is missing.", "Bulan penuh apabila tiada hari yang tertinggal."))
                    .font(.footnote).foregroundStyle(MilestoneSky.words)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(months) { month in place(month) }
            }
        }
    }
    @ViewBuilder private func place(_ month: ShelfMonth) -> some View {
        if month.ahead {
            VStack(spacing: 7) {
                Circle().strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2, 5]))
                    .frame(width: Self.size, height: Self.size)
                title(month).font(.subheadline).foregroundStyle(MilestoneSky.words.opacity(0.55))
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
        } else {
            Button { open(month) } label: {
                VStack(spacing: 7) {
                    ShelfMoon(light: waxed ? month.light : 0, full: waxed && month.full, size: Self.size)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 1.1), value: waxed)
                    VStack(spacing: 1) {
                        title(month).font(.subheadline.weight(.semibold)).foregroundStyle(month.full ? StarGold.middle : Color.white)
                        Text("\(month.written)/\(month.count)").font(.caption).foregroundStyle(MilestoneSky.words).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            .accessibilityLabel(DayNumber.noon(month.first).appFormatted(Date.FormatStyle().month(.wide).year()))
            .accessibilityValue(tr("已记 \(month.written)/\(month.count) 天", LocalizedPhrase("\(month.written) of \(month.count) days written down"), "\(month.written) daripada \(month.count) hari dicatat"))
            .accessibilityHint(tr("查看这个月", "Shows that month", "Tunjukkan bulan itu"))
            .accessibilityIdentifier("stars.shelf." + DayNumber.text(month.first))
        }
    }
    /// Its short name; January says which year begins.
    private func title(_ month: ShelfMonth) -> some View {
        let format: Date.FormatStyle = DayNumber.parts(month.first).month == 1 ? Date.FormatStyle().month(.abbreviated).year() : Date.FormatStyle().month(.abbreviated)
        return Text(DayNumber.noon(month.first).appFormatted(format)).lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// A photographed moon as full as it says. On the night it needs a rim, or a thin one could hardly be seen; a full one is
/// ringed in gold with light around it.
private struct ShelfMoon: View {
    let light: Double
    let full: Bool
    let size: CGFloat
    var body: some View {
        MoonPhotograph(phase: light)
            .frame(width: size, height: size)
            .overlay { Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8) }
            .background { MoonHalo(size: size).opacity(0.1 + 0.9 * light * light) }
            .overlay {
                Circle().trim(from: 0, to: full ? 1 : 0).stroke(StarGold.middle, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(-4)
            }
            .overlay(alignment: .topTrailing) {
                GoldStar().frame(width: 15, height: 17).scaleEffect(full ? 1 : 0.01).opacity(full ? 1 : 0).offset(x: 5, y: -5)
            }
            .accessibilityHidden(true)
    }
}
