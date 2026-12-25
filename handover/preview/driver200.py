"""The preview driver of 2.0.0: any moment of the year's story, the story playing, the picture to share and a whole year of
made-up payments. Usage: python driver.py LANE_DIR (reads driver99.swift, writes driver200.swift)."""
import sys
from pathlib import Path
lane = Path(sys.argv[1])
text = (lane / "driver99.swift").read_text(encoding="utf-8")
def swap(old, new, count=1):
    global text
    assert text.count(old) == count, (text.count(old), old[:80])
    text = text.replace(old, new)
swap('''        case "story": StoryStage()
''', '''        case "story", "scene": StoryPreview()
        case "poster": PosterPreview()
''')
start = text.index("private struct StoryStage: View {")
end = text.index("private struct EmptyWall: View {")
text = text[:start] + '''/// The year's story: playing, or one moment of one scene (`-previewScreen scene -previewScene month -previewAt 2`).
private struct StoryPreview: View {
    @EnvironmentObject private var model: LedgerModel
    static func story(_ model: LedgerModel) -> YearStory {
        let year: Int = Calendar.app.component(.year, from: Date()) - (UserDefaults.standard.bool(forKey: "previewLastYear") ? 1 : 0)
        return YearStory(ledger: model.ledger, snapshot: YearSnapshot(ledger: model.ledger, year: year))
    }
    var body: some View {
        let kept = UserDefaults.standard
        let hidden: Bool = kept.bool(forKey: "previewHidden")
        if PreviewDriver.screen == "scene", let card = YearStory.Card(rawValue: kept.string(forKey: "previewScene") ?? "") {
            let from: YearStory.Card? = kept.string(forKey: "previewFrom").flatMap { YearStory.Card(rawValue: $0) }
            YearStoryView(story: Self.story(model), hidden: hidden, still: StoryStill(card: card, time: kept.double(forKey: "previewAt"), from: from))
        } else {
            YearStoryView(story: Self.story(model), hidden: hidden)
        }
    }
}
private struct PosterPreview: View {
    @EnvironmentObject private var model: LedgerModel
    @State private var picture: UIImage?
    var body: some View {
        ZStack {
            Color.black
            if let picture { Image(uiImage: picture).resizable().scaledToFit() }
        }
        .ignoresSafeArea()
        .task {
            let stage = StoryStage(story: StoryPreview.story(model), ledger: model.ledger, hidden: false)
            if let made = try? StoryPoster.picture(stage), let data = try? Data(contentsOf: made.url) { picture = UIImage(data: data) }
        }
    }
}
''' + text[end:]
# A whole year of payments that a person could have made: the same shops again and again, one large buy, quiet days.
swap('''    /// A weekend under way, a journey ahead and one that is over.
''', '''    /// This year from a month on, for the story: `-previewYear 1` is a whole year, `-previewYear 10` began in October.
    static func year(from first: Int) -> [Expense] {
        let shops: [(String, String, Int)] = [("Tealive", "餐饮", 1_290), ("FamilyMart", "餐饮", 1_580), ("Grab", "交通", 1_640), ("Tealive", "餐饮", 1_190), ("99 Speedmart", "购物", 4_350), ("Village Park Nasi Lemak", "餐饮", 2_480),
                                               ("Shell", "交通", 6_000), ("Jaya Grocer", "购物", 9_840), ("Unifi", "账单", 12_900), ("TGV Cinemas", "娱乐", 3_200), ("Tealive", "餐饮", 1_450), ("Watsons", "购物", 5_290)]
        let zone = TimeZone.current
        let now = Date()
        let year: Int = Calendar.app.component(.year, from: now)
        let begin: Int = DayNumber.of(year: year, month: first, day: 1), today: Int = DayNumber.of(now, zone: zone)
        let busy: [Double] = [0.95, 0.78, 1.1, 0.9, 0.82, 1.18, 0.98, 1.42, 0.86, 1.08, 0.94, 0.8]
        var made: [Expense] = []
        guard begin <= today else { return [] }
        for day in begin...today {
            // Now and then a day without spending, and in spring some that nobody wrote down.
            if (day * 7) % 9 == 0 { continue }
            let month: Int = DayNumber.parts(day).month
            if month < 6 && (day * 13) % 7 < 2 { continue }
            for turn in 0..<(day == today ? 1 : 2 + day % 2) {
                let shop = shops[(day * 5 + turn * 7) % shops.count]
                let cents: Int = Int(Double(shop.2) * busy[month - 1] * (0.8 + 0.05 * Double((day + turn * 3) % 9)))
                made.append(Expense(id: "year-" + String(day) + "-" + String(turn), merchant: shop.0, cents: cents, date: DayNumber.noon(day, zone: zone).addingTimeInterval(Double(turn) * -5_400), category: shop.1))
            }
        }
        let buy: Int = DayNumber.of(year: year, month: 8, day: 15)
        if buy >= begin && buy <= today { made.append(Expense(id: "year-buy", merchant: "Apple Store", cents: 459_900, date: DayNumber.noon(buy, zone: zone), category: "购物")) }
        return made
    }
    /// A weekend under way, a journey ahead and one that is over.
''')
swap('''        if big { ledger.expenses += twoYears(day) }
''', '''        if big { ledger.expenses += twoYears(day) }
        let first: Int = UserDefaults.standard.integer(forKey: "previewYear")
        if first > 0 {
            ledger.expenses = year(from: first)
            for back in stride(from: 9, to: 150, by: 9) { ledger.setQuiet(DayNumber.of(Date()) - back, true) }
        }
''')
swap('''        let big: Bool = UserDefaults.standard.bool(forKey: "previewBig")
        guard UserDefaults''', '''        let big: Bool = UserDefaults.standard.bool(forKey: "previewBig") || UserDefaults.standard.integer(forKey: "previewYear") > 0
        guard UserDefaults''')
swap('''        if big { ledger.expenses += twoYears(day) }
''', '''        if UserDefaults.standard.bool(forKey: "previewBig") { ledger.expenses += twoYears(day) }
''')
(lane / "driver200.swift").write_text(text, encoding="utf-8", newline="\n")
print("driver200.swift", len(text.splitlines()))
