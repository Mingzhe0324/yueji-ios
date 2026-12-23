
#if DEBUG
// Design preview helper (design-preview branch only): opens a tab or a single screen, scrolls it, runs an action.
enum PreviewDriver {
    static var screen: String { UserDefaults.standard.string(forKey: "previewScreen") ?? "" }
    static var scroll: Double { UserDefaults.standard.double(forKey: "previewScroll") }
    static var action: String { UserDefaults.standard.string(forKey: "previewAction") ?? "" }
    @MainActor static func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView, scroll.frame.height > 300 { found.append(scroll) }
        for child in view.subviews { found += scrollViews(in: child) }
        return found
    }
    @MainActor static func scrollNow() {
        guard scroll > 0 else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                for view in scrollViews(in: window) {
                    let bottom: CGFloat = max(0, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
                    let y: CGFloat = min(bottom, CGFloat(scroll) - view.adjustedContentInset.top)
                    view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
                }
            }
        }
    }
}
/// A fuller made-up month for the pictures: everyday shops at everyday times.
enum PreviewExtras {
    /// Minutes after midnight for a day's sample record; today's stay early so none is in the future.
    static func minutes(_ back: Int) -> Int { back == 0 ? 25 : 60 * (9 + (back * 5) % 12) + (back * 17) % 60 }
    static func expenses(_ day: (Int) -> Date) -> [Expense] {
        let rows: [(String, Int, Int, String)] = [
            ("FamilyMart", 890, 0, "餐饮"), ("99 Speedmart", 2360, 1, "购物"), ("Tealive", 1190, 1, "餐饮"), ("PLUS Toll", 430, 1, "交通"),
            ("Village Park Nasi Lemak", 2480, 3, "餐饮"), ("Watsons", 4590, 4, "购物"), ("Shell", 5500, 9, "交通"), ("Kopitiam Lama", 760, 9, "餐饮"),
            ("Popular Bookstore", 3890, 11, "购物"), ("Klinik Mediviron", 6500, 13, "其他"), ("TGV Cinemas", 2800, 14, "娱乐"),
            ("Nasi Kandar Pelita", 1450, 15, "餐饮"), ("MR D.I.Y.", 1990, 16, "购物"), ("Oriental Kopi", 3320, 17, "餐饮"), ("Unifi", 12900, 19, "账单"),
            ("KFC", 2190, 20, "餐饮"), ("Grab", 1420, 21, "交通"), ("Parking Mid Valley", 500, 21, "交通"), ("Jaya Grocer", 7840, 22, "购物")]
        return rows.enumerated().map { index, row in
            Expense(id: "more-" + String(index), merchant: row.0, cents: row.1, date: day(row.2), category: row.3)
        }
    }
}
struct PreviewDriverRoot<Content: View>: View {
    @StateObject private var model = LedgerModel.starting()
    @ViewBuilder let content: () -> Content
    var body: some View {
        Group {
            if PreviewDriver.screen.isEmpty { content() }
            else { PreviewScreens(name: PreviewDriver.screen).environmentObject(model) }
        }
        .task {
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(900))
                PreviewDriver.scrollNow()
            }
        }
    }
}
/// The month's moon at every age.
struct PreviewMoons: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 34) {
            ForEach([0, 0.032, 0.1, 0.2, 0.32, 0.42, 0.5, 0.6, 0.7, 0.8, 0.9, 1], id: \.self) { (lit: Double) in
                VStack(spacing: 22) { MonthMoon(lit: lit); Text(String(lit)).font(.caption) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }
}
struct PreviewScreens: View {
    let name: String
    @EnvironmentObject private var model: LedgerModel
    var body: some View {
        switch name {
        case "editor": Color(uiColor: .systemGroupedBackground).sheet(isPresented: .constant(true)) { ExpenseEditor(original: nil) }
        case "category": NavigationStack { CategoryPaymentsView(category: "餐饮", month: Date()) }
        case "year": NavigationStack { YearReviewView(month: Date()) }
        case "savings": NavigationStack { SavingsGoalsView() }
        case "health": NavigationStack { MoneyHealthView() }
        case "detail": NavigationStack { ExpenseDetailView(id: "tour-e8", embeddedInNavigation: true) }
        case "settings": SettingsView(onClose: {})
        case "opening": OpeningAnimationView(sound: false, ready: true) {}
        case "moons": PreviewMoons()
        default: Text(name)
        }
    }
}
#endif
