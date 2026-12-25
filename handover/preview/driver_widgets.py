"""Puts today's widget code and a wall of moon widgets into the lane's driver99.swift. Run after driver.py.
Usage: driver_widgets.py LANE_DIR GLOW_DIR"""
from pathlib import Path
import sys
LANE, GLOW = Path(sys.argv[1]), Path(sys.argv[2])
p = LANE / 'driver99.swift'
t = p.read_text(encoding='utf-8')
start = t.index('\nimport AppIntents\nimport SwiftUI\nimport WidgetKit\n')
end = t.index('/// Days in a row for the pictures.\n')
lf = lambda name: (GLOW / 'YueJiWidgets' / name).read_text(encoding='utf-8').replace('\r\n', '\n')
budget = lf('BudgetWidget.swift')
moon = lf('MoonWidget.swift')
assert moon.count('Image("Moon")') == 1
moon = moon.replace('Image("Moon")', 'Image("MoonFriend/medium")')
for line in ('import SwiftUI\n', 'import WidgetKit\n'): assert moon.count(line) == 1; moon = moon.replace(line, '')
t = t[:start] + '\n' + budget.rstrip() + '\n\n' + moon.strip() + '\n\n' + t[end:]
assert t.count('        case "moods": MoodWall()\n') == 1
t = t.replace('        case "moods": MoodWall()\n', '        case "moods": MoodWall()\n        case "moonwidgets": MoonWidgetWall()\n        case "moonwidgets2": MoonWidgetWall(second: true)\n')
t = t.rstrip() + '''

/// The moon's widget at its real sizes, at several hours.
private struct MoonWidgetWall: View {
    var second = false
    @Environment(\\.colorScheme) private var scheme
    private func entry(_ hour: Int, run: Int, written: Bool, counts: Bool = true) -> BudgetEntry {
        let today: Int = DayNumber.of(Date())
        let date: Date = Calendar.app.date(bySettingHour: hour, minute: 20, second: 0, of: Date()) ?? Date()
        let days: [Int] = run == 0 ? (written ? [today] : [today - 3, today - 4]) : ((written ? 0 : 1)..<(run + (written ? 0 : 1))).map { today - $0 }
        var snapshot = BudgetSnapshot(month: BudgetSnapshot.monthKey(date), day: Calendar.app.startOfDay(for: date), budget: 150_000, spent: 60_000, todaySpent: 2_140,
                                      language: AppLanguage.code, hidden: false, updatedAt: date)
        if counts { snapshot.stars = StarSnapshot(WrittenDays(entries: Set(days)), today: today) }
        return BudgetEntry(date: date, snapshot: snapshot)
    }
    private func home(_ entry: BudgetEntry, _ size: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
        MoonWidgetView(entry: entry, size: size).frame(width: width, height: height)
            .background { MoonWidgetView.sky(size, hour: Calendar.app.component(.hour, from: entry.date), dark: scheme == .dark) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if second {
                    home(entry(13, run: 0, written: false), .systemMedium, 364, 170)
                    home(entry(18, run: 365, written: true), .systemMedium, 321, 148)
                    HStack(spacing: 24) {
                        home(entry(18, run: 1_240, written: true), .systemSmall, 148, 148)
                        home(entry(13, run: 0, written: false), .systemSmall, 148, 148)
                    }
                    home(entry(9, run: 9, written: false, counts: false), .systemMedium, 338, 158)
                    HStack(spacing: 24) {
                        home(entry(9, run: 9, written: false, counts: false), .systemSmall, 158, 158)
                        home(entry(21, run: 12, written: true), .systemSmall, 158, 158).environment(\\.widgetRenderingMode, .accented).background(Color.gray, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                } else {
                    home(entry(13, run: 12, written: false), .systemMedium, 364, 170)
                    home(entry(21, run: 13, written: true), .systemMedium, 364, 170)
                    HStack(spacing: 24) {
                        home(entry(13, run: 13, written: true), .systemSmall, 170, 170)
                        home(entry(21, run: 12, written: false), .systemSmall, 170, 170)
                    }
                    HStack(spacing: 24) {
                        home(entry(6, run: 12, written: false), .systemSmall, 170, 170)
                        home(entry(23, run: 13, written: true), .systemSmall, 170, 170)
                    }
                }
                HStack(spacing: 20) {
                    MoonWidgetView(entry: entry(13, run: 12, written: second), size: .accessoryCircular).frame(width: 76, height: 76).clipShape(Circle())
                    MoonWidgetView(entry: entry(13, run: 12, written: !second), size: .accessoryRectangular).frame(width: 172, height: 76)
                    MoonWidgetView(entry: entry(13, run: 12, written: true), size: .accessoryInline)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .background(LinearGradient(colors: [Color.indigo.opacity(0.35), Color.teal.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}
'''
p.write_text(t, encoding='utf-8', newline='\n')
print('driver99.swift', t.count('\n'))
