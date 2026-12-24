"""driver95.swift: driver94 plus a page with the Home Screen widgets, drawn inside the app because the lanes can't put a
widget on a Home Screen. The widget's own file is added as it is, so what is seen is what ships."""
from pathlib import Path
here = Path(__file__).resolve().parent
driver = (here / 'driver94.swift').read_text(encoding='utf-8').replace('\r\n', '\n')
old = '        case "taps": TapLab()\n'
assert driver.count(old) == 1
driver = driver.replace(old, '        case "widgets": WidgetGallery()\n' + old)
widget = (here.parent / 'next' / 'YueJiWidgets' / 'BudgetWidget.swift').read_text(encoding='utf-8').replace('\r\n', '\n')
gallery = '''
/// The Home Screen and Lock Screen sizes on an iPhone 17 (364 pt wide) and an iPhone SE (321 pt wide).
private struct WidgetGallery: View {
    private func made(_ spent: Int, today: Int, budget: Int = 150_000, hidden: Bool = false) -> BudgetSnapshot {
        BudgetSnapshot(month: BudgetSnapshot.monthKey(Date()), day: Calendar.app.startOfDay(for: Date()), budget: budget, spent: spent, todaySpent: today,
                       language: AppLanguage.code, hidden: hidden, updatedAt: Date())
    }
    private func shown(_ snapshot: BudgetSnapshot?, _ size: WidgetFamily, _ width: CGFloat, _ height: CGFloat, linked: Bool = true) -> some View {
        BudgetWidgetView(entry: BudgetEntry(date: Date(), snapshot: snapshot, linked: linked), size: size)
            .padding(16).frame(width: width, height: height)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    private func lock(_ snapshot: BudgetSnapshot?, _ size: WidgetFamily, _ width: CGFloat) -> some View {
        BudgetWidgetView(entry: BudgetEntry(date: Date(), snapshot: snapshot), size: size).frame(width: width, height: 76)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                shown(made(121_450, today: 2_140), .systemMedium, 364, 170)
                HStack(spacing: 24) {
                    shown(made(121_450, today: 2_140), .systemSmall, 170, 170)
                    shown(made(162_000, today: 9_800), .systemSmall, 170, 170)
                }
                shown(made(162_000, today: 1_239_800), .systemMedium, 321, 148)
                HStack(spacing: 24) {
                    shown(made(12_145, today: 2_140, budget: 0), .systemSmall, 148, 148)
                    shown(nil, .systemSmall, 148, 148, linked: false)
                }
                shown(made(121_450, today: 2_140, hidden: true), .systemMedium, 364, 170)
                HStack(spacing: 20) {
                    lock(made(121_450, today: 2_140), .accessoryCircular, 76)
                    lock(made(121_450, today: 2_140), .accessoryRectangular, 172)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .background(LinearGradient(colors: [Color.indigo.opacity(0.35), Color.teal.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

'''
(here / 'driver95.swift').write_text(driver + gallery + widget, encoding='utf-8', newline='\n')
print('driver95.swift', len(driver + gallery + widget))
