"""Makes the lane's driver99.swift from driver98.swift: the new screens, and a ledger with days in a row."""
from pathlib import Path
import sys
LANE = Path(sys.argv[1])
t = (LANE / 'driver98.swift').read_text(encoding='utf-8')
def change(old, new):
    global t
    assert t.count(old) == 1, (old[:90], t.count(old))
    t = t.replace(old, new)
change("""        case "taps": TapLab()
""", """        case "taps": TapLab()
        case "moods": MoodWall()
        case "moodsizes": MoodSizes()
        case "path": NavigationStack { StarPathView() }
        case "moments": NavigationStack { StarPathView() }.sheet(isPresented: .constant(true)) { StarMomentsView(days: PreviewStars.run(UserDefaults.standard.integer(forKey: "previewRun")), today: DayNumber.of(Date())) }
        case "milestone": MilestoneView(days: max(7, UserDefaults.standard.integer(forKey: "previewDays"))) {}.ignoresSafeArea()
        case "stars": StarWall()
        case "daycard": DayCardStage()
        case "reading": NavigationStack { ReadingStage() }
        case "working": NavigationStack { WaitingStage() }
        case "empty": EmptyWall()
        case "welcome": CloudWelcomeView()
        case "goal": NavigationStack { SavingsGoalDetail(id: model.ledger.savingsGoals.first?.id ?? "") }
        case "cheer": CheerStage()
        case "story": StoryStage()
""")
change("""                    if UserDefaults.standard.bool(forKey: "previewPlans") {
""", """                    if UserDefaults.standard.object(forKey: "previewRun") != nil {
                        // Days in a row up to yesterday, one of them without spending; before them one missing day, then more.
                        for key in ["dailyStar.seen.v1", "dailyStar.reached.v1", "opening.wokeDay"] { UserDefaults.standard.removeObject(forKey: key) }
                        let run: Int = UserDefaults.standard.integer(forKey: "previewRun"), today: Int = DayNumber.of(Date())
                        let shops: [(String, Int, String)] = [("Village Park", 2_480, "餐饮"), ("99 Speedmart", 2_360, "购物"), ("Grab", 1_420, "交通"), ("Tealive", 1_190, "餐饮"), ("Shell", 5_500, "交通"), ("Jaya Grocer", 7_840, "购物")]
                        ledger.expenses = []
                        for back in 1...(run + 8) where back != run + 1 {
                            if back == 3 { ledger.setQuiet(today - back, true); continue }
                            let shop = shops[back % shops.count]
                            ledger.expenses.append(Expense(id: "seed-d" + String(back), merchant: shop.0, cents: shop.1, date: DayNumber.noon(today - back), category: shop.2))
                        }
                        ledger.budgets[monthKey(Date())] = 150_000
                    }
                    if UserDefaults.standard.bool(forKey: "previewPlans") {
""")
t = t.replace("""            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(900))
                PreviewDriver.scrollNow()
            }
""", """            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(900))
                PreviewDriver.scrollNow()
            }
            switch PreviewDriver.action {
            case "bubble":
                try? await Task.sleep(for: .seconds(1.6))
                MoonHeart.shared.feel(.proud, for: 60); MoonHeart.shared.say(UserDefaults.standard.string(forKey: "previewWords") ?? tr("今天还可以花 RM 57.31。", "You can still spend RM 57.31 today.", "Anda masih boleh belanja RM 57.31 hari ini."), for: 60)
            case "cheer":
                try? await Task.sleep(for: .seconds(1.6)); MoonHeart.shared.cheer(); MoonHeart.shared.sparkle()
            default: break
            }
""")
change("MonthMoon(lit: lit);", "MoonPhotograph(phase: lit).frame(width: 78, height: 78);")
t = t.rstrip() + """

/// Days in a row for the pictures.
enum PreviewStars {
    static func run(_ days: Int) -> WrittenDays {
        let today: Int = DayNumber.of(Date())
        return WrittenDays(entries: Set((0..<max(0, days)).map { today - $0 }))
    }
}
/// Every mood, as large as beside the total.
private struct MoodWall: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
            ForEach(MoonMood.allCases, id: \\.self) { mood in
                VStack(spacing: 4) {
                    MoonFriend(mood: mood, size: 150).background { MoonGlow(size: 170) }
                    Text(mood.rawValue).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
private struct MoodSizes: View {
    private let sizes: [CGFloat] = [36, 40, 62, 78, 92, 116]
    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \\.self) { MoonFriend(mood: .happy, size: $0) } }
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \\.self) { MoonFriend(mood: .cheer, size: $0) } }
            HStack(alignment: .bottom, spacing: 8) { ForEach(sizes, id: \\.self) { MoonFriend(mood: .worried, size: $0) } }
            MoonFriend(mood: .happy, size: 262).background { MoonGlow(size: 310) }
            HStack(spacing: 14) { MoonFriend(mood: .proud, size: 132); MoonFriend(mood: .curious, size: 194) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
/// Weeks, chips and pills.
private struct StarWall: View {
    private let today: Int = DayNumber.of(Date())
    var body: some View {
        let week: [DayStar] = [.written, .written, .quiet, .missing, .written, .open, .ahead]
        VStack(spacing: 24) {
            VStack(spacing: 20) {
                WeekStars(week: week, place: 5)
                WeekStars(week: week, place: 5, width: 34)
                HStack(spacing: 14) { ForEach([DayStar.written, .open, .missing, .ahead], id: \\.self) { DayStarMark(state: $0, width: 48) } }
                HStack(spacing: 10) {
                    AnswerPill(title: StarWords.addIt, gold: false) {}
                    AnswerPill(title: StarWords.nothingToday, gold: true) {}
                }
            }
            .padding(18).background(IslandTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            HStack(spacing: 20) { ForEach([0, 1, 12, 365], id: \\.self) { days in StarChip(days: PreviewStars.run(days), today: today, sample: true) {} } }
            ReadingRow(label: "Reading and checking amounts…")
            GoldStar().frame(width: 100, height: 113)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
/// The day's card over the Overview, at rest.
private struct DayCardStage: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        let today: Int = DayNumber.of(Date()), run: Int = max(1, UserDefaults.standard.integer(forKey: "previewRun"))
        DashboardView()
            .overlay { DayCardLayer() }
            .task {
                try? await Task.sleep(for: .seconds(1))
                DailyStars.shared.card = DayDone(days: PreviewStars.run(run), today: today)
            }
    }
}
/// A page at work, and waits inside a page.
private struct WaitingStage: View {
    var body: some View {
        List {
            Section("Market price") { ReadingRow(label: "Loading market prices…", size: 56) }
            Section("Shops nearby") { ReadingRow(label: "Loading prices at shops nearby…", size: 56, patient: true) }
            Section("Entry") { Text("Lunch"); Text("RM 12.50"); Text("Food"); Text("Touch 'n Go"); Text("Today") }
        }
        .yuejiListSurface().disabled(true)
        .moonAtWork(true, "Saving")
        .navigationTitle("Incoming money").navigationBarTitleDisplayMode(.inline)
    }
}
private struct ReadingStage: View {
    private var paper: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 300, height: 420)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 420))
            UIColor.darkGray.setFill()
            for line in 0..<14 { context.fill(CGRect(x: 30, y: 40 + line * 25, width: line % 3 == 2 ? 150 : 240, height: 7)) }
        }
    }
    var body: some View {
        List {
            Section { ReceiptScanningCard(image: paper, label: "Reading and checking amounts…") }
            Section { ReadingRow(label: "Reading screenshot…") }
            Section { ReadingRow(label: "Reading on device", size: 40) }
        }
        .yuejiListSurface()
    }
}
/// A goal just reached.
private struct CheerStage: View {
    @State private var beat = 0
    var body: some View {
        NavigationStack { SavingsGoalsView() }
            .celebration(trigger: beat, message: "Goal reached: Japan trip")
            .task { try? await Task.sleep(for: .seconds(1)); beat += 1 }
    }
}
private struct StoryStage: View {
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        YearStoryView(story: YearStory(ledger: model.ledger, snapshot: YearSnapshot(ledger: model.ledger, year: Calendar.app.component(.year, from: Date()))), hidden: false)
    }
}
private struct EmptyWall: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                IslandEmptyState(title: "No entries this month", message: "Everything you add shows up here.")
                IslandEmptyState(title: "Nothing found", message: "Try another word.", mood: .worried)
                IslandEmptyState(title: "All done", message: "Nothing is waiting.", mood: .excited)
                YueJiLoadingView().frame(height: 260)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).yuejiPageSurface()
    }
}
"""
(LANE / 'driver99.swift').write_text(t, encoding='utf-8', newline='\n')
print('driver99.swift', t.count('\n'))
