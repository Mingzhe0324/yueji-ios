import Foundation
import PDFKit
import SwiftUI
import UserNotifications
import Vision

// MARK: - What is kept

/// One line of a blood test or body check. Its range is the one printed on the report; only where none was printed does
/// the usual one for adults stand in.
struct HealthResult: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    /// Its id in `BodyTest.all`; empty for a test YueJi doesn't know.
    var test = ""
    var name: String
    var value: Double
    var unit = ""
    var low: Double? = nil
    var high: Double? = nil
    /// The limit itself is already outside, as in "< 5.7".
    var open: Bool? = nil
    /// No range was printed: this is the usual one for adults.
    var usual: Bool? = nil
    /// The report's own mark, "high" or "low"; "normal" when the person says the report finds it normal.
    var mark: String? = nil
    /// It wasn't clear from the report. It isn't judged or scored until the person has looked.
    var doubt: Bool? = nil
    /// The line as it was printed, to compare with.
    var line: String? = nil
}

struct HealthReport: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var date: Date
    var place = ""
    var results: [HealthResult] = []
    /// What the iPhone's AI wrote about these results, and in which language.
    var summary: String? = nil
    var suggestions: [String]? = nil
    var language: String? = nil
}

/// When the next body check is due.
struct HealthPlan: Codable, Equatable, Sendable {
    /// Months between checks; 0 for no reminder.
    var months = 24
    /// The last check, when no report of it is kept.
    var lastCheck: Date? = nil
    /// A day the doctor gave. It comes before the months, until a report from around that day is kept.
    var nextDate: Date? = nil
    static let choices = [6, 12, 24, 36]
}

struct HealthData: Codable, Equatable, Sendable {
    var reports: [HealthReport] = []
    var plan = HealthPlan()

    var isValid: Bool {
        func text(_ value: String, _ limit: Int) -> Bool { value.count <= limit }
        func number(_ value: Double?) -> Bool { value.map { $0.isFinite && abs($0) <= 10_000_000 } ?? true }
        guard reports.count <= 200, Set(reports.map(\.id)).count == reports.count, (0...120).contains(plan.months) else { return false }
        for report in reports {
            guard !report.id.isEmpty, text(report.id, 100), text(report.place, 200), report.results.count <= 300,
                  report.date.timeIntervalSince1970.isFinite, text(report.summary ?? "", 2_000),
                  (report.suggestions ?? []).count <= 12, (report.suggestions ?? []).allSatisfy({ text($0, 600) }) else { return false }
            for result in report.results {
                guard text(result.name, 200), text(result.unit, 40), text(result.test, 60), text(result.mark ?? "", 20), text(result.line ?? "", 400),
                      number(result.value), number(result.low), number(result.high) else { return false }
            }
        }
        return true
    }
    /// Newest first.
    var ordered: [HealthReport] { reports.sorted { $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date } }
    var latest: HealthReport? { ordered.first }

    /// The day of the next check, and nothing when there is no day to count from.
    func nextCheck(calendar: Calendar = .app) -> Date? {
        if let day = plan.nextDate { return day }
        guard plan.months > 0 else { return nil }
        let days: [Date] = [latest?.date, plan.lastCheck].compactMap { $0 }
        guard let last = days.max() else { return nil }
        return calendar.date(byAdding: .month, value: plan.months, to: last)
    }
    /// Puts a report in, in place of an earlier version of it.
    mutating func save(_ report: HealthReport) {
        if let index = reports.firstIndex(where: { $0.id == report.id }) { reports[index] = report } else { reports.append(report) }
        // The check the doctor asked for has been done, so the months count again.
        if let day = plan.nextDate, report.date >= day.addingTimeInterval(-60 * 86_400) { plan.nextDate = nil }
    }
    /// Reports from a backup are added to the ones here; none here is lost or replaced.
    mutating func merge(_ other: HealthData) {
        let known: Set<String> = Set(reports.map(\.id))
        let empty: Bool = reports.isEmpty && plan == HealthPlan()
        reports.append(contentsOf: other.reports.filter { !known.contains($0.id) })
        if empty { plan = other.plan }
    }
    /// The same test in the newest report before `report`, when it was measured in the same unit.
    func earlier(_ result: HealthResult, than report: HealthReport) -> (value: Double, date: Date)? {
        for older in ordered where older.id != report.id && older.date < report.date {
            let match: HealthResult? = older.results.first {
                result.test.isEmpty ? $0.name.lowercased() == result.name.lowercased() : $0.test == result.test
            }
            if let match, match.unit == result.unit { return (match.value, older.date) }
        }
        return nil
    }
}

// MARK: - How far from its range

enum HealthLevel: Int, Comparable, Sendable {
    case inRange, slight, clear, urgent
    static func < (left: HealthLevel, right: HealthLevel) -> Bool { left.rawValue < right.rawValue }
    /// What it adds to the score.
    var points: Int {
        switch self {
        case .inRange: return 100
        case .slight: return 70
        case .clear: return 40
        case .urgent: return 10
        }
    }
    func words(above: Bool) -> String {
        switch self {
        case .inRange: return tr("正常范围内", "In range", "Dalam julat")
        case .slight: return above ? tr("略高", "A little high", "Sedikit tinggi") : tr("略低", "A little low", "Sedikit rendah")
        case .clear: return above ? tr("偏高", "High", "Tinggi") : tr("偏低", "Low", "Rendah")
        case .urgent: return above ? tr("非常高", "Very high", "Sangat tinggi") : tr("非常低", "Very low", "Sangat rendah")
        }
    }
    var color: Color {
        switch self {
        case .inRange: return IslandPalette.mint
        case .slight: return IslandPalette.pumpkin
        case .clear, .urgent: return IslandPalette.coral
        }
    }
}

extension HealthResult {
    var known: BodyTest? { BodyTest.find(test) }
    var title: String { known?.name() ?? name }
    /// -1 under the range, 0 inside, 1 over it; nil when there is no range.
    var byFigures: Int? {
        let strict: Bool = open == true
        if let high, value > high || (strict && low == nil && value == high) { return 1 }
        if let low, value < low || (strict && high == nil && value == low) { return -1 }
        return low == nil && high == nil ? nil : 0
    }
    /// What the figures and the lab's own mark say, sure or not.
    var reading: Int? {
        if mark == "normal" { return 0 }
        let figures: Int? = byFigures
        if let figures, figures != 0 { return figures }
        if mark == "high" { return 1 }
        if mark == "low" { return -1 }
        return figures
    }
    var isOutside: Bool { reading == 1 || reading == -1 }
    /// The same, and nil until a doubt is settled.
    var side: Int? { doubt == true ? nil : reading }
    var level: HealthLevel? {
        guard let side else { return nil }
        guard side != 0 else { return .inRange }
        let above: Bool = side > 0
        if let known, let measured = known.inBase(value, unit: unit) {
            if let limit = above ? known.urgentHigh : known.urgentLow, (above ? measured >= limit : measured <= limit) { return .urgent }
            if let limit = above ? known.clearHigh : known.clearLow { return (above ? measured >= limit : measured <= limit) ? .clear : .slight }
        }
        if above, let times = known?.clearTimes, let high { return value > high * times ? .clear : .slight }
        // No set limit: how far past its range, next to how wide that range is.
        if let low, let high, high > low {
            let past: Double = above ? value - high : low - value
            return past / (high - low) > 0.25 ? .clear : .slight
        }
        if let limit = above ? high : low, limit > 0 { return abs(value - limit) / limit > 0.15 ? .clear : .slight }
        return .slight
    }
    static func figure(_ value: Double) -> String { String(format: "%g", (value * 1_000).rounded() / 1_000) }
    var figure: String { Self.figure(value) }
    /// "3.9–6.0", "below 5.7" or "above 1.0".
    var rangeText: String {
        if let low, let high { return Self.figure(low) + "–" + Self.figure(high) }
        if let high {
            let limit: String = Self.figure(high)
            return tr("低于 \(limit)", LocalizedPhrase("below \(limit)"), "bawah \(limit)")
        }
        if let low {
            let limit: String = Self.figure(low)
            return tr("高于 \(limit)", LocalizedPhrase("above \(limit)"), "atas \(limit)")
        }
        return ""
    }
    /// The usual range for adults, where the report printed none.
    mutating func fillUsualRange() {
        guard low == nil, high == nil, mark == nil, let known, known.low != nil || known.high != nil,
              let factor = known.factor(unit) else { return }
        func converted(_ limit: Double?) -> Double? { limit.map { ($0 / factor * 10).rounded() / 10 } }
        low = converted(known.low); high = converted(known.high)
        open = known.open ? true : nil
        usual = true
    }
}

// MARK: - The score

/// 0–100, worked out the same way every time: a result inside its range counts 100, a little outside 70, clearly outside
/// 40, far outside 10. Results are averaged within a part of the body, then the parts, so twenty blood counts don't
/// drown one high blood sugar. Nor can an average hide a bad result: see `cap`.
struct HealthScore: Equatable {
    struct Part: Identifiable, Equatable {
        let area: HealthArea
        let score: Int
        let judged: Int
        let outside: Int
        var id: String { area.rawValue }
    }
    /// Weakest first.
    let parts: [Part]
    let judged: Int
    /// The furthest from their range first.
    let outside: [HealthResult]
    let score: Int?
    /// Fewer results than this say too little.
    static let minimum = 3
    static func cap(_ worst: HealthLevel) -> Int {
        switch worst {
        case .inRange, .slight: return 100
        case .clear: return 79
        case .urgent: return 39
        }
    }
    init(_ report: HealthReport) {
        var points: [HealthArea: [Int]] = [:]
        var beyond: [HealthArea: Int] = [:]
        var found: [HealthResult] = []
        var worst = HealthLevel.inRange
        var count = 0
        for result in report.results {
            guard let level = result.level else { continue }
            let area: HealthArea = result.known?.area ?? .other
            points[area, default: []].append(level.points)
            count += 1
            guard level != .inRange else { continue }
            beyond[area, default: 0] += 1
            found.append(result)
            worst = max(worst, level)
        }
        var built: [Part] = []
        var sum = 0.0
        for area in HealthArea.allCases {
            guard let list = points[area], !list.isEmpty else { continue }
            let average: Double = Double(list.reduce(0, +)) / Double(list.count)
            sum += average
            built.append(Part(area: area, score: Int(average.rounded()), judged: list.count, outside: beyond[area] ?? 0))
        }
        parts = built.enumerated().sorted { $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score < $1.element.score }.map(\.element)
        judged = count
        outside = found.enumerated().sorted { left, right in
            let one: Int = left.element.level?.rawValue ?? 0, other: Int = right.element.level?.rawValue ?? 0
            return one == other ? left.offset < right.offset : one > other
        }.map(\.element)
        score = count >= Self.minimum ? min(Int((sum / Double(built.count)).rounded()), Self.cap(worst)) : nil
    }
    var worst: HealthLevel { outside.first?.level ?? .inRange }
    static func grade(_ score: Int) -> String {
        if score >= 90 { return tr("状态很好", "In good shape", "Sangat baik") }
        if score >= 80 { return tr("大致良好", "Mostly good", "Kebanyakannya baik") }
        if score >= 60 { return tr("有几项要留意", "A few things to work on", "Beberapa perkara perlu dijaga") }
        return tr("请去看医生", "Please see a doctor", "Sila jumpa doktor")
    }
}

enum HealthArea: String, CaseIterable, Identifiable, Sendable {
    case sugar, heart, body, liver, kidney, blood, thyroid, vitamins, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sugar: return tr("血糖", "Blood sugar", "Gula darah")
        case .heart: return tr("胆固醇与血脂", "Cholesterol & fats", "Kolesterol & lemak")
        case .body: return tr("血压与体重", "Blood pressure & weight", "Tekanan darah & berat")
        case .liver: return tr("肝脏", "Liver", "Hati")
        case .kidney: return tr("肾脏与电解质", "Kidneys & salts", "Buah pinggang & garam")
        case .blood: return tr("血液", "Blood count", "Kiraan darah")
        case .thyroid: return tr("甲状腺", "Thyroid", "Tiroid")
        case .vitamins: return tr("维生素与铁", "Vitamins & iron", "Vitamin & zat besi")
        case .other: return tr("其他检查", "Other tests", "Ujian lain")
        }
    }
    var symbol: String {
        switch self {
        case .sugar: return "cube.fill"
        case .heart: return "heart.fill"
        case .body: return "figure.stand"
        case .liver: return "cross.vial.fill"
        case .kidney: return "drop.fill"
        case .blood: return "testtube.2"
        case .thyroid: return "bolt.heart.fill"
        case .vitamins: return "leaf.fill"
        case .other: return "list.bullet.clipboard.fill"
        }
    }
}

// MARK: - The tests YueJi knows

/// A test by the names labs print for it. The usual ranges and the limits after them follow the Malaysian guidelines for
/// diabetes, blood pressure, cholesterol and weight; where men and women differ there is no usual range.
struct BodyTest: Identifiable, Sendable {
    let id: String
    let area: HealthArea
    let topic: HealthTopic
    let name: @Sendable () -> String
    /// Lower case, words only.
    let aliases: [String]
    var base = ""
    /// Another unit → what turns it into the base one.
    var units: [String: Double] = [:]
    var low: Double? = nil
    var high: Double? = nil
    var open = false
    /// From here it is clearly outside, in the base unit.
    var clearLow: Double? = nil
    var clearHigh: Double? = nil
    /// From here a doctor should hear about it today.
    var urgentLow: Double? = nil
    var urgentHigh: Double? = nil
    /// Clearly outside from this many times the top of the range.
    var clearTimes: Double? = nil

    func factor(_ unit: String) -> Double? { unit == base ? 1 : units[unit] }
    func inBase(_ value: Double, unit: String) -> Double? { factor(unit).map { value * $0 } }

    static let all: [BodyTest] = sugar + fats + body + liver + kidney + salts + cells + whiteCells + glands + vitamins + others
    private static let byID: [String: BodyTest] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    static func find(_ id: String) -> BodyTest? { id.isEmpty ? nil : byID[id] }

    private static let sugar: [BodyTest] = [
        BodyTest(id: "glucose.fasting", area: .sugar, topic: .sugar, name: { tr("空腹血糖", "Fasting sugar", "Gula puasa") },
                 aliases: ["fasting glucose", "glucose fasting", "fasting blood sugar", "fasting blood glucose", "fasting plasma glucose", "glukosa puasa", "gula darah puasa", "fbs", "fpg", "空腹血糖"],
                 base: "mmol/L", units: ["mg/dL": 0.0555], low: 3.9, high: 6, clearLow: 3.5, clearHigh: 7, urgentLow: 3, urgentHigh: 20),
        BodyTest(id: "glucose.random", area: .sugar, topic: .sugar, name: { tr("随机血糖", "Random sugar", "Gula rawak") },
                 aliases: ["random glucose", "glucose random", "random blood sugar", "random blood glucose", "glukosa rawak", "rbs", "随机血糖"],
                 base: "mmol/L", units: ["mg/dL": 0.0555], low: 3.9, high: 7.8, clearLow: 3.5, clearHigh: 11.1, urgentLow: 3, urgentHigh: 20),
        BodyTest(id: "glucose", area: .sugar, topic: .sugar, name: { tr("血糖", "Blood sugar", "Gula darah") },
                 aliases: ["glucose", "blood glucose", "blood sugar", "glukosa", "gula darah", "血糖", "葡萄糖"],
                 base: "mmol/L", units: ["mg/dL": 0.0555], clearLow: 3.5, clearHigh: 7, urgentLow: 3, urgentHigh: 20),
        BodyTest(id: "hba1c", area: .sugar, topic: .sugar, name: { tr("糖化血红蛋白 HbA1c", "HbA1c (3-month sugar)", "HbA1c (gula 3 bulan)") },
                 aliases: ["hba1c", "glycated haemoglobin", "glycated hemoglobin", "glycosylated haemoglobin", "glycosylated hemoglobin", "haemoglobin a1c", "hemoglobin a1c", "a1c", "糖化血红蛋白", "糖化血色素"],
                 base: "%", high: 5.7, open: true, clearHigh: 6.3),
    ]
    private static let fats: [BodyTest] = [
        BodyTest(id: "cholesterol", area: .heart, topic: .cholesterol, name: { tr("总胆固醇", "Total cholesterol", "Jumlah kolesterol") },
                 aliases: ["total cholesterol", "cholesterol total", "cholesterol", "kolesterol jumlah", "jumlah kolesterol", "kolesterol", "总胆固醇", "胆固醇"],
                 base: "mmol/L", units: ["mg/dL": 0.02586], high: 5.2, clearHigh: 6.2),
        BodyTest(id: "ldl", area: .heart, topic: .cholesterol, name: { tr("低密度胆固醇 LDL", "LDL cholesterol", "Kolesterol LDL") },
                 aliases: ["ldl cholesterol", "cholesterol ldl", "ldl c", "ldl", "low density lipoprotein", "kolesterol ldl", "低密度脂蛋白胆固醇", "低密度脂蛋白", "低密度胆固醇"],
                 base: "mmol/L", units: ["mg/dL": 0.02586], high: 3, clearHigh: 4.1),
        BodyTest(id: "hdl", area: .heart, topic: .goodCholesterol, name: { tr("高密度胆固醇 HDL", "HDL (good) cholesterol", "Kolesterol HDL (baik)") },
                 aliases: ["hdl cholesterol", "cholesterol hdl", "hdl c", "hdl", "high density lipoprotein", "kolesterol hdl", "高密度脂蛋白胆固醇", "高密度脂蛋白", "高密度胆固醇"],
                 base: "mmol/L", units: ["mg/dL": 0.02586], low: 1),
        BodyTest(id: "nonhdl", area: .heart, topic: .cholesterol, name: { tr("非高密度胆固醇", "Non-HDL cholesterol", "Kolesterol bukan HDL") },
                 aliases: ["non hdl cholesterol", "non hdl c", "non hdl", "nonhdl", "cholesterol non hdl", "非高密度脂蛋白胆固醇", "非高密度胆固醇"],
                 base: "mmol/L", units: ["mg/dL": 0.02586], high: 3.8, clearHigh: 4.9),
        BodyTest(id: "vldl", area: .heart, topic: .triglycerides, name: { tr("极低密度胆固醇 VLDL", "VLDL cholesterol", "Kolesterol VLDL") },
                 aliases: ["vldl cholesterol", "cholesterol vldl", "vldl c", "vldl", "极低密度脂蛋白胆固醇"], base: "mmol/L"),
        BodyTest(id: "triglycerides", area: .heart, topic: .triglycerides, name: { tr("甘油三酯", "Triglycerides", "Trigliserida") },
                 aliases: ["triglycerides", "triglyceride", "trigliserida", "trigliserid", "甘油三酯", "三酸甘油酯"],
                 base: "mmol/L", units: ["mg/dL": 0.01129], high: 1.7, clearHigh: 2.3, urgentHigh: 11.3),
        BodyTest(id: "cholesterol.ratio", area: .heart, topic: .cholesterol, name: { tr("总胆固醇 / HDL 比", "Cholesterol to HDL ratio", "Nisbah kolesterol HDL") },
                 aliases: ["total cholesterol hdl ratio", "total cholesterol hdl cholesterol ratio", "cholesterol hdl ratio", "chol hdl ratio", "chol hdl", "tc hdl ratio", "tc hdl", "total hdl cholesterol ratio", "ratio total cholesterol hdl"],
                 high: 5),
    ]
    private static let body: [BodyTest] = [
        BodyTest(id: "pressure.high", area: .body, topic: .pressure, name: { tr("血压（高压）", "Blood pressure, upper", "Tekanan darah atas") },
                 aliases: ["systolic", "systolic blood pressure", "systolic bp", "sistolik", "收缩压", "高压"],
                 base: "mmHg", low: 90, high: 129, clearLow: 80, clearHigh: 140, urgentHigh: 180),
        BodyTest(id: "pressure.low", area: .body, topic: .pressure, name: { tr("血压（低压）", "Blood pressure, lower", "Tekanan darah bawah") },
                 aliases: ["diastolic", "diastolic blood pressure", "diastolic bp", "diastolik", "舒张压", "低压"],
                 base: "mmHg", low: 60, high: 84, clearLow: 50, clearHigh: 90, urgentHigh: 120),
        BodyTest(id: "pulse", area: .body, topic: .pulse, name: { tr("脉搏", "Pulse", "Nadi") },
                 aliases: ["pulse", "pulse rate", "heart rate", "resting heart rate", "nadi", "kadar nadi", "脉搏", "心率"],
                 base: "bpm", low: 60, high: 100, clearLow: 45, clearHigh: 120),
        BodyTest(id: "bmi", area: .body, topic: .weight, name: { tr("体重指数 BMI", "BMI", "BMI") },
                 aliases: ["bmi", "body mass index", "indeks jisim badan", "体重指数", "身体质量指数"],
                 base: "kg/m²", units: ["": 1], low: 18.5, high: 22.9, clearLow: 16, clearHigh: 27.5),
        BodyTest(id: "waist", area: .body, topic: .weight, name: { tr("腰围", "Waist", "Lilitan pinggang") },
                 aliases: ["waist", "waist circumference", "lilitan pinggang", "ukur lilit pinggang", "腰围"], base: "cm"),
    ]
    private static let liver: [BodyTest] = [
        BodyTest(id: "alt", area: .liver, topic: .liver, name: { tr("谷丙转氨酶 ALT", "ALT (liver)", "ALT (hati)") },
                 aliases: ["alt", "sgpt", "alt sgpt", "sgpt alt", "alanine aminotransferase", "alanine transaminase", "谷丙转氨酶", "丙氨酸氨基转移酶"], base: "U/L", clearTimes: 2),
        BodyTest(id: "ast", area: .liver, topic: .liver, name: { tr("谷草转氨酶 AST", "AST (liver)", "AST (hati)") },
                 aliases: ["ast", "sgot", "ast sgot", "sgot ast", "aspartate aminotransferase", "aspartate transaminase", "谷草转氨酶", "天门冬氨酸氨基转移酶"], base: "U/L", clearTimes: 2),
        BodyTest(id: "alp", area: .liver, topic: .liver, name: { tr("碱性磷酸酶 ALP", "ALP (liver, bone)", "ALP (hati, tulang)") },
                 aliases: ["alp", "alkaline phosphatase", "alkaline phosphatase alp", "碱性磷酸酶"], base: "U/L", clearTimes: 1.5),
        BodyTest(id: "ggt", area: .liver, topic: .liver, name: { tr("谷氨酰转肽酶 GGT", "GGT (liver)", "GGT (hati)") },
                 aliases: ["ggt", "gamma gt", "g gt", "gamma glutamyl transferase", "gamma glutamyl transpeptidase", "谷氨酰转肽酶", "谷氨酰转移酶"], base: "U/L", clearTimes: 2),
        BodyTest(id: "bilirubin", area: .liver, topic: .liver, name: { tr("总胆红素", "Total bilirubin", "Jumlah bilirubin") },
                 aliases: ["total bilirubin", "bilirubin total", "t bilirubin", "bilirubin", "jumlah bilirubin", "总胆红素"], base: "µmol/L", clearTimes: 1.5),
        BodyTest(id: "bilirubin.direct", area: .liver, topic: .liver, name: { tr("直接胆红素", "Direct bilirubin", "Bilirubin langsung") },
                 aliases: ["direct bilirubin", "bilirubin direct", "conjugated bilirubin", "bilirubin conjugated", "d bilirubin", "直接胆红素"], base: "µmol/L", clearTimes: 1.5),
        BodyTest(id: "bilirubin.indirect", area: .liver, topic: .liver, name: { tr("间接胆红素", "Indirect bilirubin", "Bilirubin tidak langsung") },
                 aliases: ["indirect bilirubin", "bilirubin indirect", "unconjugated bilirubin", "bilirubin unconjugated", "间接胆红素"], base: "µmol/L", clearTimes: 1.5),
        BodyTest(id: "protein", area: .liver, topic: .protein, name: { tr("总蛋白", "Total protein", "Jumlah protein") },
                 aliases: ["total protein", "protein total", "jumlah protein", "总蛋白"], base: "g/L"),
        BodyTest(id: "albumin", area: .liver, topic: .protein, name: { tr("白蛋白", "Albumin", "Albumin") }, aliases: ["albumin", "白蛋白"], base: "g/L"),
        BodyTest(id: "globulin", area: .liver, topic: .protein, name: { tr("球蛋白", "Globulin", "Globulin") }, aliases: ["globulin", "球蛋白"], base: "g/L"),
        BodyTest(id: "agratio", area: .liver, topic: .protein, name: { tr("白球比 A/G", "A/G ratio", "Nisbah A/G") },
                 aliases: ["a g ratio", "ag ratio", "albumin globulin ratio", "alb glob ratio", "白球比"]),
    ]
    private static let kidney: [BodyTest] = [
        BodyTest(id: "creatinine", area: .kidney, topic: .kidney, name: { tr("肌酐", "Creatinine", "Kreatinin") },
                 aliases: ["creatinine", "kreatinin", "肌酐"], base: "µmol/L", units: ["mg/dL": 88.4], clearTimes: 1.3),
        BodyTest(id: "egfr", area: .kidney, topic: .kidney, name: { tr("肾功能 eGFR", "Kidney function (eGFR)", "Fungsi buah pinggang (eGFR)") },
                 aliases: ["egfr", "e gfr", "gfr", "estimated gfr", "estimated glomerular filtration rate", "glomerular filtration rate", "egfr ckd epi", "ckd epi egfr", "肾小球滤过率", "估算肾小球滤过率"],
                 base: "mL/min", low: 60, clearLow: 60, urgentLow: 15),
        BodyTest(id: "urea", area: .kidney, topic: .kidney, name: { tr("尿素", "Urea", "Urea") }, aliases: ["urea", "blood urea", "blood urea nitrogen", "bun", "尿素", "尿素氮"], base: "mmol/L", clearTimes: 1.5),
        BodyTest(id: "uric", area: .kidney, topic: .uric, name: { tr("尿酸", "Uric acid", "Asid urik") }, aliases: ["uric acid", "urate", "asid urik", "尿酸"], base: "µmol/L", units: ["mmol/L": 1_000, "mg/dL": 59.48]),
    ]
    private static let salts: [BodyTest] = [
        BodyTest(id: "sodium", area: .kidney, topic: .salts, name: { tr("钠", "Sodium", "Natrium") }, aliases: ["sodium", "natrium", "sodium na", "钠"],
                 base: "mmol/L", units: ["mEq/L": 1], low: 135, high: 145, clearLow: 130, clearHigh: 150, urgentLow: 120, urgentHigh: 160),
        BodyTest(id: "potassium", area: .kidney, topic: .salts, name: { tr("钾", "Potassium", "Kalium") }, aliases: ["potassium", "kalium", "potassium k", "钾"],
                 base: "mmol/L", units: ["mEq/L": 1], low: 3.5, high: 5.1, clearLow: 3, clearHigh: 5.5, urgentLow: 2.5, urgentHigh: 6.5),
        BodyTest(id: "chloride", area: .kidney, topic: .salts, name: { tr("氯", "Chloride", "Klorida") }, aliases: ["chloride", "klorida", "chloride cl", "氯"],
                 base: "mmol/L", units: ["mEq/L": 1], low: 98, high: 107),
        BodyTest(id: "calcium", area: .kidney, topic: .salts, name: { tr("钙", "Calcium", "Kalsium") }, aliases: ["calcium", "kalsium", "total calcium", "钙"],
                 base: "mmol/L", clearLow: 2, clearHigh: 2.8),
        BodyTest(id: "phosphate", area: .kidney, topic: .salts, name: { tr("磷", "Phosphate", "Fosfat") }, aliases: ["phosphate", "inorganic phosphate", "phosphorus", "fosfat", "磷"], base: "mmol/L"),
        BodyTest(id: "magnesium", area: .kidney, topic: .salts, name: { tr("镁", "Magnesium", "Magnesium") }, aliases: ["magnesium", "镁"], base: "mmol/L"),
        BodyTest(id: "bicarbonate", area: .kidney, topic: .salts, name: { tr("碳酸氢盐", "Bicarbonate", "Bikarbonat") }, aliases: ["bicarbonate", "total co2", "carbon dioxide", "bikarbonat", "碳酸氢盐"], base: "mmol/L"),
    ]
    private static let cells: [BodyTest] = [
        BodyTest(id: "haemoglobin", area: .blood, topic: .red, name: { tr("血红蛋白", "Haemoglobin", "Hemoglobin") },
                 aliases: ["haemoglobin", "hemoglobin", "hb", "hgb", "血红蛋白", "血色素"], base: "g/dL", units: ["g/L": 0.1], clearLow: 10, clearHigh: 18.5, urgentLow: 7),
        BodyTest(id: "redcells", area: .blood, topic: .red, name: { tr("红细胞", "Red blood cells", "Sel darah merah") },
                 aliases: ["red blood cells", "red blood cell", "red blood cell count", "red cell count", "total red blood cell", "rbc", "rbc count", "sel darah merah", "红细胞", "红血球"], base: "×10¹²/L"),
        BodyTest(id: "haematocrit", area: .blood, topic: .red, name: { tr("红细胞压积", "Haematocrit", "Hematokrit") },
                 aliases: ["haematocrit", "hematocrit", "packed cell volume", "pcv", "hct", "hematokrit", "红细胞压积", "血细胞比容"], base: "%"),
        BodyTest(id: "mcv", area: .blood, topic: .red, name: { tr("红细胞平均体积 MCV", "Red cell size (MCV)", "Saiz sel merah (MCV)") },
                 aliases: ["mcv", "mean cell volume", "mean corpuscular volume", "平均红细胞体积", "红细胞平均体积"], base: "fL", low: 80, high: 100),
        BodyTest(id: "mch", area: .blood, topic: .red, name: { tr("平均血红蛋白量 MCH", "Haemoglobin per cell (MCH)", "Hemoglobin setiap sel (MCH)") },
                 aliases: ["mch", "mean cell haemoglobin", "mean cell hemoglobin", "mean corpuscular haemoglobin", "mean corpuscular hemoglobin", "平均血红蛋白量"], base: "pg"),
        BodyTest(id: "mchc", area: .blood, topic: .red, name: { tr("平均血红蛋白浓度 MCHC", "Haemoglobin strength (MCHC)", "Kepekatan hemoglobin (MCHC)") },
                 aliases: ["mchc", "mean cell haemoglobin concentration", "mean cell hemoglobin concentration", "mean corpuscular haemoglobin concentration", "mean corpuscular hemoglobin concentration", "mean cell hb concentration", "平均血红蛋白浓度"], base: "g/dL"),
        BodyTest(id: "rdw", area: .blood, topic: .red, name: { tr("红细胞分布宽度 RDW", "Red cell variation (RDW)", "Variasi sel merah (RDW)") },
                 aliases: ["rdw", "rdw cv", "red cell distribution width", "red cell distribution width cv", "红细胞分布宽度"], base: "%"),
        BodyTest(id: "platelets", area: .blood, topic: .platelets, name: { tr("血小板", "Platelets", "Platelet") },
                 aliases: ["platelets", "platelet", "platelet count", "plt", "platelets count", "kiraan platelet", "血小板"], base: "×10⁹/L", low: 150, high: 450, clearLow: 100, clearHigh: 600, urgentLow: 50, urgentHigh: 1_000),
    ]
    private static let whiteCells: [BodyTest] = [
        BodyTest(id: "whitecells", area: .blood, topic: .white, name: { tr("白细胞", "White blood cells", "Sel darah putih") },
                 aliases: ["white blood cells", "white blood cell", "white blood cell count", "white cell count", "total white blood cell", "total white cell count", "wbc", "wbc count", "twbc", "twc", "sel darah putih", "白细胞", "白血球"],
                 base: "×10⁹/L", low: 4, high: 11, clearLow: 3, clearHigh: 15, urgentLow: 1, urgentHigh: 50),
        BodyTest(id: "neutrophils", area: .blood, topic: .white, name: { tr("中性粒细胞", "Neutrophils", "Neutrofil") }, aliases: ["neutrophils", "neutrophil", "neutrofil", "中性粒细胞"]),
        BodyTest(id: "lymphocytes", area: .blood, topic: .white, name: { tr("淋巴细胞", "Lymphocytes", "Limfosit") }, aliases: ["lymphocytes", "lymphocyte", "limfosit", "淋巴细胞"]),
        BodyTest(id: "monocytes", area: .blood, topic: .white, name: { tr("单核细胞", "Monocytes", "Monosit") }, aliases: ["monocytes", "monocyte", "monosit", "单核细胞"]),
        BodyTest(id: "eosinophils", area: .blood, topic: .white, name: { tr("嗜酸性粒细胞", "Eosinophils", "Eosinofil") }, aliases: ["eosinophils", "eosinophil", "eosinofil", "嗜酸性粒细胞"]),
        BodyTest(id: "basophils", area: .blood, topic: .white, name: { tr("嗜碱性粒细胞", "Basophils", "Basofil") }, aliases: ["basophils", "basophil", "basofil", "嗜碱性粒细胞"]),
    ]
    private static let glands: [BodyTest] = [
        BodyTest(id: "tsh", area: .thyroid, topic: .thyroid, name: { tr("促甲状腺激素 TSH", "TSH", "TSH") },
                 aliases: ["tsh", "thyroid stimulating hormone", "thyroid stimulating hormone tsh", "促甲状腺激素"], base: "mIU/L", units: ["µIU/mL": 1, "mU/L": 1], clearLow: 0.1, clearHigh: 10),
        BodyTest(id: "ft4", area: .thyroid, topic: .thyroid, name: { tr("游离甲状腺素 FT4", "Free T4", "T4 bebas") }, aliases: ["free t4", "ft4", "free thyroxine", "t4 free", "游离甲状腺素", "游离t4"], base: "pmol/L"),
        BodyTest(id: "ft3", area: .thyroid, topic: .thyroid, name: { tr("游离三碘甲状腺原氨酸 FT3", "Free T3", "T3 bebas") }, aliases: ["free t3", "ft3", "free triiodothyronine", "t3 free", "游离t3"], base: "pmol/L"),
    ]
    private static let vitamins: [BodyTest] = [
        BodyTest(id: "vitamind", area: .vitamins, topic: .vitaminD, name: { tr("维生素 D", "Vitamin D", "Vitamin D") },
                 aliases: ["vitamin d", "hydroxy vitamin d", "vitamin d total", "total vitamin d", "vitamin d hydroxy", "hydroxyvitamin d", "维生素d"], base: "nmol/L", units: ["ng/mL": 2.496], clearLow: 30),
        BodyTest(id: "vitaminb12", area: .vitamins, topic: .iron, name: { tr("维生素 B12", "Vitamin B12", "Vitamin B12") }, aliases: ["vitamin b12", "b12", "cobalamin", "维生素b12"], base: "pmol/L"),
        BodyTest(id: "folate", area: .vitamins, topic: .iron, name: { tr("叶酸", "Folate", "Folat") }, aliases: ["folate", "folic acid", "serum folate", "asid folik", "叶酸"], base: "nmol/L"),
        BodyTest(id: "ferritin", area: .vitamins, topic: .iron, name: { tr("铁蛋白", "Ferritin (iron store)", "Feritin (simpanan zat besi)") }, aliases: ["ferritin", "feritin", "铁蛋白"], base: "µg/L", units: ["ng/mL": 1], clearTimes: 2),
        BodyTest(id: "iron", area: .vitamins, topic: .iron, name: { tr("血清铁", "Iron", "Zat besi") }, aliases: ["iron", "serum iron", "zat besi", "血清铁"], base: "µmol/L"),
    ]
    private static let others: [BodyTest] = [
        BodyTest(id: "crp", area: .other, topic: .inflammation, name: { tr("C 反应蛋白 CRP", "CRP (inflammation)", "CRP (keradangan)") },
                 aliases: ["crp", "c reactive protein", "hs crp", "hscrp", "high sensitivity crp", "high sensitivity c reactive protein", "c反应蛋白", "反应蛋白"], base: "mg/L", clearTimes: 2),
        BodyTest(id: "esr", area: .other, topic: .inflammation, name: { tr("血沉 ESR", "ESR (inflammation)", "ESR (keradangan)") }, aliases: ["esr", "erythrocyte sedimentation rate", "血沉", "红细胞沉降率"], base: "mm/hr", clearTimes: 2),
        BodyTest(id: "psa", area: .other, topic: .marker, name: { tr("前列腺抗原 PSA", "PSA (prostate)", "PSA (prostat)") }, aliases: ["psa", "total psa", "psa total", "prostate specific antigen", "前列腺特异性抗原"], base: "ng/mL"),
        BodyTest(id: "cea", area: .other, topic: .marker, name: { tr("癌胚抗原 CEA", "CEA", "CEA") }, aliases: ["cea", "carcinoembryonic antigen", "carcino embryonic antigen", "癌胚抗原"], base: "ng/mL"),
        BodyTest(id: "afp", area: .other, topic: .marker, name: { tr("甲胎蛋白 AFP", "AFP", "AFP") }, aliases: ["afp", "alpha fetoprotein", "alpha feto protein", "甲胎蛋白"], base: "ng/mL"),
        BodyTest(id: "ca125", area: .other, topic: .marker, name: { tr("CA 125", "CA 125", "CA 125") }, aliases: ["ca125"], base: "U/mL"),
        BodyTest(id: "ca199", area: .other, topic: .marker, name: { tr("CA 19-9", "CA 19-9", "CA 19-9") }, aliases: ["ca199"], base: "U/mL"),
    ]
}

// MARK: - What helps

/// What a result is about, so three cholesterol figures give one piece of advice and not three.
enum HealthTopic: String, CaseIterable, Sendable {
    case sugar, cholesterol, goodCholesterol, triglycerides, pressure, pulse, weight, liver, protein, kidney, uric, salts
    case red, white, platelets, thyroid, vitaminD, iron, inflammation, marker, other
}

struct HealthAdvice: Identifiable, Equatable {
    let topic: HealthTopic
    let level: HealthLevel
    let above: Bool
    let title: String
    let text: String
    var id: String { topic.rawValue }
}

extension HealthAdvice {
    /// One piece of advice a topic, the most pressing first.
    static func list(_ score: HealthScore) -> [HealthAdvice] {
        var result: [HealthAdvice] = []
        for item in score.outside {
            let topic: HealthTopic = item.known?.topic ?? .other
            guard !result.contains(where: { $0.topic == topic }), let level = item.level else { continue }
            let above: Bool = (item.side ?? 1) > 0
            let words: (title: String, text: String) = advice(topic, above: above)
            result.append(HealthAdvice(topic: topic, level: level, above: above, title: words.title, text: words.text))
        }
        return result
    }
    static func advice(_ topic: HealthTopic, above: Bool) -> (title: String, text: String) {
        switch topic {
        case .sugar:
            return above
                ? (tr("少喝甜的", "Cut sweet drinks first", "Kurangkan minuman manis dahulu"),
                   tr("先戒含糖饮料，像奶茶、汽水和果汁。白饭减量或换成糙米，饭后走 10 到 15 分钟。请问医生是否要再验一次。", "Start with milk tea, soft drinks and juice. Take less white rice or choose brown, and walk 10 to 15 minutes after a meal. Ask a doctor whether to test again.", "Mulakan dengan teh tarik, minuman ringan dan jus. Kurangkan nasi putih atau pilih beras perang, dan berjalan 10 hingga 15 minit selepas makan. Tanya doktor sama ada perlu diuji semula."))
                : (tr("按时吃饭", "Eat at regular times", "Makan pada waktu tetap"),
                   tr("别跳过正餐。发抖、冒汗或头晕时，先吃点甜的。如果你在服糖尿病药，请告诉医生。", "Don't skip meals. If you feel shaky, sweaty or dizzy, have something sweet. Tell your doctor if you take diabetes medicine.", "Jangan langkau waktu makan. Jika menggigil, berpeluh atau pening, ambil sesuatu yang manis. Beritahu doktor jika anda mengambil ubat kencing manis."))
        case .cholesterol:
            return (tr("换掉油炸和椰浆", "Swap fried food and santan", "Gantikan makanan bergoreng dan santan"),
                    tr("少吃油炸、椰浆和肥肉，多吃鱼、豆类和燕麦。每周快走 150 分钟。医生可能会在 3 个月后复查。", "Have less fried food, coconut milk and fatty meat, and more fish, beans and oats. Walk briskly for 150 minutes a week. A doctor may test again in 3 months.", "Kurangkan makanan bergoreng, santan dan daging berlemak, lebihkan ikan, kekacang dan oat. Berjalan pantas 150 minit seminggu. Doktor mungkin menguji semula dalam 3 bulan."))
        case .goodCholesterol:
            return above
                ? (tr("请问医生", "Ask about this one", "Tanya tentang ini"),
                   tr("好胆固醇偏高通常不用担心，下次看医生时提一下就好。", "High good cholesterol is rarely a worry. Mention it at your next visit.", "Kolesterol baik yang tinggi jarang membimbangkan. Sebut pada lawatan seterusnya."))
                : (tr("多动，提高好胆固醇", "Move more to raise good cholesterol", "Lebih bergerak untuk menaikkan kolesterol baik"),
                   tr("规律运动、戒烟、少吃甜食，都能让好胆固醇上升。", "Regular exercise, not smoking and less sugar all raise it.", "Senaman tetap, tidak merokok dan kurang gula semuanya membantu."))
        case .triglycerides:
            return above
                ? (tr("少糖、少酒", "Less sugar and alcohol", "Kurangkan gula dan alkohol"),
                   tr("甘油三酯最受糖、白米白面和酒影响。验血前若没空腹，数值也会偏高。", "This one follows sugar, white rice and flour, and alcohol most. It also reads high if you ate before the test.", "Ini paling dipengaruhi gula, nasi dan tepung putih, serta alkohol. Bacaannya juga tinggi jika anda makan sebelum ujian."))
                : (tr("不用担心", "Nothing to worry about", "Tidak perlu risau"),
                   tr("甘油三酯偏低很少是问题。", "A low figure here is rarely a problem.", "Bacaan rendah di sini jarang menjadi masalah."))
        case .pressure:
            return above
                ? (tr("少盐，在家量血压", "Less salt, and measure at home", "Kurangkan garam dan ukur di rumah"),
                   tr("少喝汤、少吃方便面和酱料。坐下休息 5 分钟后再量，连续一周同一时间记录，拿给医生看。", "Go easy on soup, instant noodles and sauces. Sit for 5 minutes, then measure at the same time each day for a week, and show a doctor the readings.", "Kurangkan sup, mi segera dan sos. Duduk 5 minit, kemudian ukur pada waktu sama setiap hari selama seminggu dan tunjukkan kepada doktor."))
                : (tr("多喝水，慢慢起身", "Drink enough and stand up slowly", "Minum cukup dan bangun perlahan-lahan"),
                   tr("没有不舒服通常没关系。常头晕或晕倒，请去看医生。", "It is usually fine if you feel well. See a doctor if you often feel dizzy or faint.", "Biasanya tidak mengapa jika anda sihat. Jumpa doktor jika kerap pening atau pengsan."))
        case .pulse:
            return (tr("休息后再量", "Measure again at rest", "Ukur semula ketika rehat"),
                    tr("咖啡、紧张和走动都会影响脉搏。休息时仍然这样，或心慌、头晕，请去看医生。", "Coffee, nerves and walking all change it. See a doctor if it stays this way at rest, or if your heart flutters or you feel dizzy.", "Kopi, gementar dan berjalan boleh mengubahnya. Jumpa doktor jika ia kekal begini ketika rehat, atau jika berdebar atau pening."))
        case .weight:
            return above
                ? (tr("先减 5%", "Aim to lose 5% first", "Sasarkan turun 5% dahulu"),
                   tr("减掉体重的 5%，血糖、血压和胆固醇都会改善。每餐半盘蔬菜，并且每天多走路。", "Losing 5% of your weight helps blood sugar, blood pressure and cholesterol together. Fill half the plate with vegetables and walk more each day.", "Menurunkan 5% berat badan membantu gula, tekanan darah dan kolesterol sekali gus. Isi separuh pinggan dengan sayur dan lebih banyak berjalan setiap hari."))
                : (tr("吃够，增加体重", "Eat enough to gain", "Makan cukup untuk menambah berat"),
                   tr("每餐加蛋、鱼、豆腐或坚果。如果体重是自己掉的，请去看医生。", "Add eggs, fish, tofu or nuts to each meal. See a doctor if you lost weight without trying.", "Tambah telur, ikan, tauhu atau kacang pada setiap hidangan. Jumpa doktor jika berat turun tanpa sebab."))
        case .liver:
            return above
                ? (tr("让肝脏休息", "Give your liver a rest", "Rehatkan hati anda"),
                   tr("先不喝酒。把正在吃的药、保健品和草药列给医生看，它们常是原因。脂肪肝也会这样，减重有帮助。", "Skip alcohol for now. Show a doctor every medicine, supplement and herbal product you take, as these are common causes. So is a fatty liver, which losing weight helps.", "Elakkan alkohol buat masa ini. Tunjukkan kepada doktor semua ubat, suplemen dan herba yang diambil kerana ia punca biasa. Begitu juga hati berlemak, yang bertambah baik apabila berat turun."))
                : (tr("多半不要紧", "Usually not a concern", "Biasanya tidak membimbangkan"),
                   tr("偏低多半没有意义，下次看医生时提一下。", "A low figure seldom means anything. Mention it at your next visit.", "Bacaan rendah jarang bermakna. Sebut pada lawatan seterusnya."))
        case .protein:
            return (tr("请问医生", "Ask about this one", "Tanya tentang ini"),
                    tr("缺水、饮食、肝或肾都会影响它，要和其他结果一起看。", "Too little water, diet, the liver and the kidneys all affect it, so it is read together with the other results.", "Kurang air, pemakanan, hati dan buah pinggang semuanya mempengaruhinya, jadi ia dibaca bersama keputusan lain."))
        case .kidney:
            return (tr("保护肾脏", "Look after your kidneys", "Jaga buah pinggang anda"),
                    tr("喝足够的水，控制血压和血糖。没问过医生前，别常吃布洛芬一类的止痛药。请问医生何时复查。", "Drink enough water and keep blood pressure and sugar in check. Avoid regular painkillers such as ibuprofen unless a doctor agrees. Ask when to test again.", "Minum air secukupnya dan kawal tekanan darah serta gula. Elakkan ubat tahan sakit seperti ibuprofen secara kerap tanpa nasihat doktor. Tanya bila perlu diuji semula."))
        case .uric:
            return above
                ? (tr("少内脏、海鲜和啤酒", "Less offal, seafood and beer", "Kurangkan organ dalaman, makanan laut dan bir"),
                   tr("多喝水，少喝甜饮料。脚趾或关节突然红肿疼痛，请去看医生。", "Drink more water and fewer sweet drinks. See a doctor if a toe or joint suddenly turns red, swollen and painful.", "Minum lebih air dan kurangkan minuman manis. Jumpa doktor jika jari kaki atau sendi tiba-tiba merah, bengkak dan sakit."))
                : (tr("多半不要紧", "Usually not a concern", "Biasanya tidak membimbangkan"),
                   tr("偏低多半没有意义，下次看医生时提一下。", "A low figure seldom means anything. Mention it at your next visit.", "Bacaan rendah jarang bermakna. Sebut pada lawatan seterusnya."))
        case .salts:
            return (tr("请问医生要不要复查", "Ask whether to repeat it", "Tanya sama ada perlu diulang"),
                    tr("药物、缺水，甚至抽血的过程都会影响它。别自己补充盐分或钾。", "Medicines, too little water and even the way blood was drawn can shift it. Don't take extra salt or potassium on your own.", "Ubat, kurang air dan cara darah diambil boleh mengubahnya. Jangan ambil garam atau kalium tambahan sendiri."))
        case .red:
            return above
                ? (tr("多喝水，再验一次", "Drink enough, then test again", "Minum cukup, kemudian uji semula"),
                   tr("缺水和吸烟都会让它偏高。请问医生是否复查。", "Too little water and smoking both raise it. Ask a doctor about a repeat test.", "Kurang air dan merokok menaikkannya. Tanya doktor tentang ujian semula."))
                : (tr("多吃含铁的食物", "Eat more iron", "Makan lebih zat besi"),
                   tr("红肉、鱼、蛋、菠菜和豆类含铁，配水果更好吸收。请让医生找出原因，地中海贫血也会这样。", "Red meat, fish, eggs, spinach and beans have iron, and fruit helps you absorb it. Let a doctor find the cause: thalassaemia can look the same.", "Daging merah, ikan, telur, bayam dan kekacang mengandungi zat besi, dan buah membantu penyerapan. Biar doktor mencari puncanya: talasemia juga kelihatan sama."))
        case .white:
            return (tr("多半和感染有关", "Often an infection", "Selalunya jangkitan"),
                    tr("感冒、过敏或药物都会影响白细胞。请问医生几周后要不要复查；发烧就早点去。", "A cold, an allergy or a medicine can change it. Ask a doctor about a repeat in a few weeks, and go sooner if you have a fever.", "Selesema, alahan atau ubat boleh mengubahnya. Tanya doktor tentang ujian semula dalam beberapa minggu, dan pergi lebih awal jika demam."))
        case .platelets:
            return above
                ? (tr("请问医生要不要复查", "Ask whether to repeat it", "Tanya sama ada perlu diulang"),
                   tr("感染或缺铁后常会偏高，多半会自己恢复。", "It often rises after an infection or when iron is low, and mostly settles by itself.", "Ia sering naik selepas jangkitan atau apabila zat besi rendah, dan biasanya pulih sendiri."))
                : (tr("留意瘀青和出血", "Watch for bruises and bleeding", "Perhatikan lebam dan pendarahan"),
                   tr("请让医生复查。发烧、牙龈出血或容易瘀青，当天就去，可能是骨痛热症。", "Have a doctor repeat it. Go the same day if you have a fever, bleeding gums or easy bruising: it could be dengue.", "Minta doktor mengulanginya. Pergi pada hari sama jika demam, gusi berdarah atau mudah lebam: mungkin denggi."))
        case .thyroid:
            return (tr("让医生一起看", "Let a doctor read these together", "Biar doktor menilai bersama"),
                    tr("甲状腺会影响体重、精神和心跳，但很容易治疗。医生通常会再验一次才决定。", "The thyroid affects weight, energy and heartbeat, and is very treatable. A doctor usually tests again before deciding.", "Tiroid mempengaruhi berat, tenaga dan degupan jantung, dan mudah dirawat. Doktor biasanya menguji semula sebelum membuat keputusan."))
        case .vitaminD:
            return above
                ? (tr("检查你的补充剂", "Check your supplements", "Semak suplemen anda"),
                   tr("偏高通常来自补充剂。请把它们拿给医生或药剂师看。", "A high figure usually comes from supplements. Show them to a doctor or pharmacist.", "Bacaan tinggi biasanya daripada suplemen. Tunjukkan kepada doktor atau ahli farmasi."))
                : (tr("晒点早晨的太阳", "Get some morning sun", "Dapatkan cahaya matahari pagi"),
                   tr("每天早晨晒 10 到 15 分钟，多吃鱼和蛋。要吃补充剂，先问医生或药剂师剂量。", "Take 10 to 15 minutes of morning sun and eat fish and eggs. Ask a doctor or pharmacist how much before you take a supplement.", "Dapatkan 10 hingga 15 minit cahaya pagi dan makan ikan serta telur. Tanya doktor atau ahli farmasi tentang jumlah sebelum mengambil suplemen."))
        case .iron:
            return above
                ? (tr("请问医生", "Ask about this one", "Tanya tentang ini"),
                   tr("补充剂、炎症或脂肪肝都会让它偏高。没查清楚前，先别补铁。", "Supplements, inflammation or a fatty liver can raise it. Don't take iron until you know why.", "Suplemen, keradangan atau hati berlemak boleh menaikkannya. Jangan ambil zat besi sehingga tahu puncanya."))
                : (tr("从食物里补", "Get more from food", "Dapatkan lebih daripada makanan"),
                   tr("多吃肉、鱼、蛋、绿叶菜和豆类。吃素的人尤其要留意 B12。请问医生原因。", "Eat meat, fish, eggs, leafy greens and beans. Vegetarians should watch B12 most. Ask a doctor for the cause.", "Makan daging, ikan, telur, sayur hijau dan kekacang. Vegetarian perlu memberi perhatian kepada B12. Tanya doktor tentang puncanya."))
        case .inflammation:
            return (tr("过几周再验", "Test again in a few weeks", "Uji semula dalam beberapa minggu"),
                    tr("感冒、受伤或感染后都会升高，只看一次说明不了什么。一直偏高就要找原因。", "A cold, an injury or an infection raises it, so one reading says little. If it stays up, a doctor should look for the cause.", "Selesema, kecederaan atau jangkitan menaikkannya, jadi satu bacaan tidak memberi banyak maklumat. Jika kekal tinggi, doktor perlu mencari puncanya."))
        case .marker:
            return (tr("请和医生谈，不要自己猜", "Talk to a doctor, don't guess", "Bincang dengan doktor, jangan teka"),
                    tr("很多无害的原因也会让它升高，单看这项不能说明得了什么病。医生会决定要不要再查。", "Many harmless things raise it, and by itself it doesn't show an illness. A doctor decides whether to look further.", "Banyak perkara yang tidak berbahaya menaikkannya, dan ia sahaja tidak menunjukkan penyakit. Doktor akan menentukan sama ada perlu diperiksa lanjut."))
        case .other:
            return (tr("请问医生这项的意思", "Ask what this one means", "Tanya maksud keputusan ini"),
                    tr("月记不认识这项检查，只知道它在报告的范围之外。看医生时带上报告。", "YueJi doesn't know this test, only that it is outside the report's range. Take the report with you to a doctor.", "YueJi tidak mengenali ujian ini, hanya tahu ia di luar julat laporan. Bawa laporan kepada doktor."))
        }
    }
}

// MARK: - Reading a report

enum HealthReadFailure: LocalizedError, Equatable {
    case locked, wrongPassword, unreadable, nothingFound
    var errorDescription: String? {
        switch self {
        case .locked: return tr("这份报告有密码。", "This report has a password.", "Laporan ini mempunyai kata laluan.")
        case .wrongPassword: return tr("密码不对，请再试一次。", "That password didn't work. Try again.", "Kata laluan itu tidak betul. Cuba lagi.")
        case .unreadable: return tr("这个文件打不开。请选 20 MB 以内、最多 30 页的 PDF 或照片。", "This file can't be opened. Choose a PDF or photo up to 20 MB and 30 pages.", "Fail ini tidak dapat dibuka. Pilih PDF atau foto sehingga 20 MB dan 30 halaman.")
        case .nothingFound: return tr("没有在报告里找到检查结果。可以换一份更清楚的文件，或自己输入。", "No results were found in this report. Try a clearer file, or type them in.", "Tiada keputusan ditemui dalam laporan ini. Cuba fail yang lebih jelas, atau taip sendiri.")
        }
    }
}

/// Turns a report into results. Everything is read on the iPhone, line by line: the test's name, its value, its unit and
/// the range printed beside it. A line that isn't clearly all of that is left out rather than guessed.
enum HealthReader {
    struct Draft: Equatable, Sendable {
        var results: [HealthResult] = []
        var date: Date? = nil
        var place = ""
        /// Lines with a figure and a unit that the rules couldn't place.
        var unread: [String] = []
    }
    /// A piece of text where it stands on the page; `y` counts from the top.
    struct Piece: Sendable {
        let text: String
        let x: Double
        let y: Double
        let height: Double
    }

    // MARK: Words

    private static let patterns = NSCache<NSString, NSRegularExpression>()
    private static func find(_ pattern: String, _ text: String) -> [NSTextCheckingResult] {
        let regex: NSRegularExpression
        if let known = patterns.object(forKey: pattern as NSString) { regex = known }
        else {
            guard let made = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
            patterns.setObject(made, forKey: pattern as NSString); regex = made
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
    private static func has(_ pattern: String, _ text: String) -> Bool { !find(pattern, text).isEmpty }
    private static func swap(_ text: String, _ pattern: String, _ with: String) -> String {
        text.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
    }
    /// The line with its figures left and every other digit gone: those in units (10⁹/L, 1.73 m²) and in names (25-OH, CA 19-9).
    static func clean(_ line: String) -> String {
        var text: String = line
        let plain: [(String, String)] = [("–", "-"), ("—", "-"), ("−", "-"), ("≤", "<="), ("≥", ">="), ("×", "x"), ("µ", "u"), ("μ", "u"), ("²", "2"), ("³", "3"),
                                         ("⁹", "9"), ("⁶", "6"), ("¹²", "12"), ("：", ":"), ("（", "("), ("）", ")"), ("＜", "<"), ("＞", ">"), ("\u{00A0}", " "), ("\t", " ")]
        for (old, new) in plain { text = text.replacingOccurrences(of: old, with: new) }
        let rules: [(String, String)] = [
            (#"(?:x\s*|\*\s*|(?<![\d.]))10\s*(?:\^|\*|e)?\s*\(?\s*9\s*\)?\s*/\s*l\b"#, " giga/l "), (#"(?:x\s*|\*\s*|(?<![\d.]))10\s*(?:\^|\*|e)?\s*\(?\s*3\s*\)?\s*/\s*(?:ul|mm3|cmm)\b"#, " giga/l "),
            (#"(?:x\s*|\*\s*|(?<![\d.]))10\s*(?:\^|\*|e)?\s*\(?\s*12\s*\)?\s*/\s*l\b"#, " tera/l "), (#"(?:x\s*|\*\s*|(?<![\d.]))10\s*(?:\^|\*|e)?\s*\(?\s*6\s*\)?\s*/\s*(?:ul|mm3|cmm)\b"#, " tera/l "),
            (#"\*+"#, " * "), (#"/\s*1\.73\s*m\s*\^?\s*2?"#, ""),
            // "mmol / L" and a photo's "mmol/I" are one unit, and no "L" for low. An age is no figure.
            (#"\s*/\s*(?=(?:l|ul|dl|ml|hr|h|hour|min)\b)"#, "/"), (#"\b([munp]?mol|meq|[mu]?i?u|[munp]?g)\s*/\s*[i1|](?![\w/.])"#, "$1/l"),
            (#"(?:[<>]=?\s*)?\b\d{1,3}(?:\s*-\s*\d{1,3})?\s*(?:years?|yrs?|tahun)\b|(?:[<>]=?\s*)?\d{1,3}(?:\s*-\s*\d{1,3})?\s*岁"#, " "), (#"\bkg\s*/\s*m\s*\^?\s*2\b"#, "kg/m2"), (#"\b25\s*-?\s*\(?\s*oh\s*\)?"#, "hydroxy"), (#"\b25\s*-?\s*hydroxy"#, "hydroxy"),
            (#"\bca\s*-?\s*19\s*[-.]\s*9\b"#, "ca199"), (#"\bca\s*-?\s*125\b"#, "ca125"), (#"\bhb\s*a\s*1\s*c\b"#, "hba1c"), (#"\bvitamin\s+b\s*-?\s*12\b"#, "vitamin b12"),
            (#"\bt\s*-?\s*([34])\b(?!\.\d)"#, "t$1"), (#"\b\d{1,2}\s*-?\s*(?:hours?|hrs?|jam)\b"#, "hour"), (#"^\s*\d{1,2}\s*[.)]\s+(?=\S*[^\d\s.])"#, ""), (#"\s+"#, " "),
        ]
        for (old, new) in rules { text = swap(text, old, new) }
        return text.trimmingCharacters(in: .whitespaces)
    }
    /// Lower-case words; "LDL-Cholesterol (calc.)" is "ldl cholesterol calc".
    static func words(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    private static let unitNames: [(String, String)] = [
        ("giga/l", "×10⁹/L"), ("tera/l", "×10¹²/L"), (#"ml/min"#, "mL/min"), (#"mmol/mol"#, "mmol/mol"), (#"mmol/l"#, "mmol/L"), (#"umol/l"#, "µmol/L"), (#"nmol/l"#, "nmol/L"),
        (#"pmol/l"#, "pmol/L"), (#"meq/l"#, "mEq/L"), (#"(?:miu|uiu)/ml"#, "µIU/mL"), (#"miu/l"#, "mIU/L"), (#"mu/l"#, "mU/L"), (#"i?u/ml"#, "U/mL"), (#"i?u/l"#, "U/L"),
        (#"mg/dl"#, "mg/dL"), (#"ug/dl"#, "µg/dL"), (#"ng/dl"#, "ng/dL"), (#"g/dl"#, "g/dL"), (#"mg/l"#, "mg/L"), (#"ug/l"#, "µg/L"), (#"ng/ml"#, "ng/mL"), (#"pg/ml"#, "pg/mL"),
        (#"g/l"#, "g/L"), (#"mm\s*/\s*(?:1\s*)?(?:hr|h|hour)"#, "mm/hr"), (#"mm\s*hg"#, "mmHg"), (#"kg/m2"#, "kg/m²"), (#"(?:bpm|beats?/min|/min)"#, "bpm"), (#"fl"#, "fL"), (#"pg"#, "pg"), (#"cm"#, "cm"),
    ]
    static func unit(in text: String) -> String {
        for (pattern, name) in unitNames where has("(?<![a-z/])" + pattern + "(?![a-z/])", text.replacingOccurrences(of: " /", with: "/").replacingOccurrences(of: "/ ", with: "/")) { return name }
        return text.contains("%") ? "%" : ""
    }

    // MARK: One line

    private static let number = #"(?<![\p{L}\d.,^*/])(\d{1,6}(?:,\d{3})*(?:\.\d+)?)(?![\d^*]|[.,]\d|/\d)"#
    private static let span = #"(?<![\d.\p{L}])(\d+(?:\.\d+)?)\s*(?:-|~|to|hingga|至)\s*(\d+(?:\.\d+)?)(?![\d.]|\s*[-/]\s*\d)"#
    private static let limit = #"(<=|>=|<|>|up to|less than|kurang daripada|lebih daripada|below|above|more than|at least|低于|高于|小于|大于)\s*(\d+(?:\.\d+)?)(?!\d)"#
    private static let urine = #"\b(?:urine|urinary|urinalysis|feme|air kencing|stool|faeces|najis)\b|尿液|尿常规|粪便"#
    private static let heading = #"\b(?:blood|haematology|hematology|lipid|liver|renal|kidney|serum|plasma|biochemistry|thyroid|diabetes|darah|hati|electrolytes|vitamin|tumou?r|serology)\b|血|肝|肾"#
    /// "Blood  Negative" is a line of a urine test, not the heading of the next one.
    private static let answer = #"\b(?:negative|positive|nil|trace|normal|negatif|positif|clear)\b|阴性|阳性|\+"#
    /// Words that make a line an explanation, or another test than the name in it.
    private static let foreign: Set<String> = ["ratio", "urine", "urinary", "estimated", "average", "mean", "below", "above", "less", "more", "than", "target", "goal", "risk", "desirable", "optimal",
        "should", "between", "range", "reference", "previous", "antibody", "antibodies", "receptor", "binding", "saturation", "borderline", "diabetic", "diabetes", "prediabetes", "impaired", "increased",
        "patients", "if", "ldl", "hdl", "vldl", "non", "kencing", "nisbah", "page", "date", "tarikh"]
    private static let sentence: Set<String> = ["below", "above", "less", "more", "than", "target", "goal", "desirable", "optimal", "should", "between", "range", "reference", "previous", "risk", "patients", "if", "the",
        "is", "are", "page", "date", "tarikh", "age", "umur", "tel", "fax", "phone", "height", "weight", "tinggi", "berat", "borderline", "prediabetes", "diabetic", "impaired", "urine", "kencing"]
    private static let names: [(alias: String, test: BodyTest)] = {
        var list: [(alias: String, test: BodyTest)] = []
        for test in BodyTest.all { for alias in test.aliases { list.append((alias, test)) } }
        return list.sorted { $0.alias.count > $1.alias.count }
    }()
    private static let wholeNames: Set<String> = Set(names.map(\.alias))
    /// A Chinese name may end in "count" or "concentration". Anything else beside it makes another test of it: 转铁蛋白
    /// isn't 铁蛋白.
    private static func named(_ label: String) -> String {
        let parts: [String] = words(label).map { word in
            guard !wholeNames.contains(word) else { return word }
            for ending in ["计数", "浓度", "测定", "含量"] where word.count > ending.count && word.hasSuffix(ending) { return String(word.dropLast(ending.count)) }
            return word
        }
        return " " + parts.joined(separator: " ") + " "
    }
    /// The test a name stands for: the longest known name in it, unless a word beside that makes it something else.
    static func test(named label: String) -> BodyTest? {
        let text: String = named(label)
        for (alias, test) in names {
            guard text.contains(" " + alias + " ") else { continue }
            var rest: String = text
            // A bilingual report names it twice.
            for other in test.aliases.sorted(by: { $0.count > $1.count }) {
                rest = rest.replacingOccurrences(of: " " + other + " ", with: " ")
            }
            let left: [String] = rest.split(separator: " ").map(String.init)
            guard left.count <= 6, !left.contains(where: { foreign.contains($0) || $0.contains("比值") || $0.contains("尿液") }) else { return nil }
            return test
        }
        return nil
    }
    private static func flag(_ token: String) -> String? {
        switch token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]*,;")).lowercased() {
        case "h", "hh", "high", "tinggi", "↑", "偏高": return "high"
        case "l", "ll", "low", "rendah", "↓", "偏低": return "low"
        default: return nil
        }
    }
    private static func amount(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: "")) }

    // MARK: Ranges

    enum Sex: Equatable, Sendable { case male, female }
    /// Between a line and the ones that go on with its range.
    private static let seam = "¦"

    /// A range or a limit printed on a line, with the words that belong to it.
    private struct Band {
        var place: NSRange
        var low: Double?
        var high: Double?
        var open = false
        var label = ""
        /// 1 is a range for healthy people, -1 one for what is too high or too low, 0 doesn't say.
        var tier = 0
        var sex: Sex? = nil
        func holds(_ value: Double) -> Bool { Limits(low: low, high: high, open: open).hold(value) }
    }
    private struct Amount {
        var place: NSRange
        var figure: Double
        var whole: Bool
    }
    private struct Parts {
        var free: [Amount]
        var bands: [Band]
        /// The value itself was printed as a limit, "< 0.5".
        var least = false
    }
    /// What a result is judged by, put together from everything printed beside it.
    private struct Limits {
        var low: Double? = nil
        var high: Double? = nil
        var open = false
        var found: Bool { low != nil || high != nil }
        func hold(_ value: Double) -> Bool {
            if let low, value < low || (open && high == nil && value == low) { return false }
            if let high, value > high || (open && low == nil && value == high) { return false }
            return found
        }
    }

    private static let healthy = #"\b(?:normal|desirable|optimal|optimum|sufficient|sufficiency|adequate|acceptable|ideal|healthy|negative|recommended|reference|ref|target|baik|disyorkan|rujukan|nondiabetic)\b|正常|理想|合适|参考|充足"#
    private static let healthyPhrase = #"\b(?:non|not|no|bukan)\s+diab\w*|\blow(?:er)? (?:\w+ ){0,2}risk\b|\brisiko rendah\b|\bnear optimal\b|低风险|非糖尿病"#
    private static let unhealthy = #"\b(?:borderline|deficien\w*|insufficien\w*|inadequate|risk|risiko|diabet\w*|prediabet\w*|impaired|elevated|increased|raised|reduced|decreased|abnormal|undesirable|overweight|obes\w*|underweight|severe|moderate|mild|failure|toxic\w*|poor|very|above optimal|hyper\w*|hypo\w*|sempadan|kurang|berisiko|kencing manis)\b|边缘|临界|糖尿病|缺乏|不足|升高|过高|过低|风险"#
    private static let highOrLow = #"\b(?:high|low|tinggi|rendah)\b|偏高|偏低|^[高低]$"#
    private static let lowWords = #"\b(?:low|deficien\w*|insufficien\w*|inadequate|under\w*|reduced|decreased|hypo\w*|rendah|kurang)\b|偏低|不足|缺乏|过低|低"#
    private static func quality(_ text: String) -> Int {
        let plain: String = words(text).joined(separator: " ")
        guard !plain.isEmpty else { return 0 }
        if has(healthyPhrase, plain) { return 1 }
        if has(unhealthy, plain) || has(highOrLow, plain) { return -1 }
        return has(healthy, plain) ? 1 : 0
    }
    /// "High" beside a range may be the lab's mark on the value, not the name of the range: only "High > 6.2" and
    /// "Low < 1.0" name theirs, and a range with two ends further along the line.
    private static func tier(_ band: Band, _ text: String, outermost: Bool) -> Int {
        let kind: Int = quality(text)
        let plain: String = words(text).joined(separator: " ")
        guard kind < 0, !has(unhealthy, plain) else { return kind }
        let under: Bool = has(lowWords, plain)
        if band.low != nil, band.high != nil { return outermost ? 0 : -1 }
        return under == (band.high != nil) ? -1 : 0
    }
    private static func sexed(_ text: String) -> Sex? {
        let list: Set<String> = Set(words(text))
        let women: Bool = !list.isDisjoint(with: ["female", "females", "women", "woman", "perempuan", "wanita", "f", "女", "女性"])
        let men: Bool = !list.isDisjoint(with: ["male", "males", "men", "man", "lelaki", "m", "男", "男性"])
        return women == men ? nil : women ? .female : .male
    }
    private static func bands(in text: String) -> [Band] {
        let line = text as NSString
        var spans: [Band] = []
        for match in find(span, text) {
            guard let one = amount(line.substring(with: match.range(at: 1))), let two = amount(line.substring(with: match.range(at: 2))), one < two else { continue }
            spans.append(Band(place: match.range, low: one, high: two))
        }
        var all: [Band] = spans
        for match in find(limit, text) {
            guard !spans.contains(where: { NSIntersectionRange($0.place, match.range).length > 0 }), let edge = amount(line.substring(with: match.range(at: 2))) else { continue }
            let sign: String = line.substring(with: match.range(at: 1)).lowercased()
            let lowest: Bool = [">", ">=", "above", "more than", "at least", "lebih daripada", "高于", "大于"].contains(sign)
            all.append(Band(place: match.range, low: lowest ? edge : nil, high: lowest ? nil : edge, open: !["<=", ">=", "up to", "at least"].contains(sign)))
        }
        return all.sorted { $0.place.location < $1.place.location }
    }
    /// The figures of a line and its ranges; nil when it holds no value.
    private static func parts(_ text: String) -> Parts? {
        let line = text as NSString
        var found: [Band] = bands(in: text)
        var free: [Amount] = []
        for match in find(number, text) {
            guard !found.contains(where: { NSIntersectionRange($0.place, match.range).length > 0 }) else { continue }
            let printed: String = line.substring(with: match.range(at: 1))
            if let figure = amount(printed) { free.append(Amount(place: match.range, figure: figure, whole: !printed.contains("."))) }
        }
        guard free.isEmpty else { return Parts(free: free, bands: found) }
        // "< 0.5   < 5.0": too little to measure, then the range. Words between them make it a list of ranges instead.
        guard found.count >= 2, let first = found.first, first.low == nil || first.high == nil, let edge = first.low ?? first.high else { return nil }
        let between: String = part(line, NSMaxRange(first.place), found[1].place.location)
        guard quality(between) == 0, sexed(between) == nil else { return nil }
        found.removeFirst()
        return Parts(free: [Amount(place: first.place, figure: edge, whole: false)], bands: found, least: true)
    }
    private static func part(_ line: NSString, _ from: Int, _ to: Int) -> String {
        from < to ? line.substring(with: NSRange(location: from, length: to - from)) : ""
    }
    /// Gives each range its words: those before it, or those after it on reports that print "< 5.7 Normal".
    private static func labelled(_ text: String, _ parts: Parts) -> (bands: [Band], after: Bool) {
        guard !parts.bands.isEmpty else { return ([], false) }
        let line = text as NSString
        var list: [Band] = parts.bands
        let places: [NSRange] = parts.free.map(\.place) + list.map(\.place)
        func before(_ index: Int) -> String {
            let start: Int = list[index].place.location
            guard let from = places.map({ NSMaxRange($0) }).filter({ $0 <= start }).max() else { return parts.free.isEmpty ? part(line, 0, start) : "" }
            return part(line, from, start).components(separatedBy: seam).last ?? ""
        }
        func after(_ index: Int) -> String {
            let end: Int = NSMaxRange(list[index].place)
            let to: Int = places.map(\.location).filter { $0 >= end }.min() ?? line.length
            return part(line, end, to).components(separatedBy: seam).first ?? ""
        }
        let last: Int = list.count - 1
        let leads: Bool = tier(list[0], before(0), outermost: true) != 0 || sexed(before(0)) != nil
        let follows: Bool = !leads && (tier(list[last], after(last), outermost: true) != 0 || sexed(after(last)) != nil)
        var sex: Sex? = nil
        for index in list.indices {
            let words: String = follows ? after(index) : before(index)
            list[index].label = words
            list[index].tier = tier(list[index], words, outermost: index == (follows ? last : 0))
            if let named = sexed(words) { sex = named } else if follows { sex = nil }
            list[index].sex = sex
        }
        return (list, follows)
    }
    /// The one range for a healthy person out of all that are printed. nil: the ranges are for men and women, and the
    /// report doesn't say which.
    private static func limits(_ bands: [Band], sex: Sex?) -> Limits? {
        var list: [Band] = bands
        if list.contains(where: { $0.sex != nil }) {
            guard let sex else { return nil }
            list = list.filter { $0.sex == sex }
        }
        let good: [Band] = list.filter { $0.tier > 0 }
        if let first = good.first {
            var joined: Band = first
            // "Optimal < 2.6, near optimal 2.6 - 3.3" is one stretch.
            for band in good.dropFirst() {
                guard let top = joined.high, let low = band.low, low >= top * 0.95, low <= top * 1.05 + 0.011 else { continue }
                joined.high = band.high
                if band.high != nil { joined.open = band.open }
            }
            return Limits(low: joined.low, high: joined.high, open: joined.open)
        }
        if let plain = list.first(where: { $0.tier == 0 }) { return Limits(low: plain.low, high: plain.high, open: plain.open) }
        // Only what is too high or too low is named: healthy is the rest.
        var rest = Limits()
        for band in list where band.high == nil {
            if let edge = band.low, edge < (rest.high ?? .infinity) { rest.high = edge; rest.open = !band.open }
        }
        for band in list where band.low == nil {
            if let edge = band.high, edge > (rest.low ?? -.infinity) { rest.low = edge; rest.open = !band.open }
        }
        for band in list {
            guard let low = band.low, let high = band.high else { continue }
            let plain: String = words(band.label).joined(separator: " ")
            let under: Bool = has(lowWords, plain) || (rest.high == nil && rest.low != nil)
            if under { if high > (rest.low ?? -.infinity) { rest.low = high; rest.open = false } }
            else if low < (rest.high ?? .infinity) { rest.high = low; rest.open = true }
        }
        if let low = rest.low, let high = rest.high, low >= high { return Limits() }
        return rest
    }
    /// Tests where only too much counts, and where only too little does. A limit the other way round belongs to something
    /// else on the line.
    private static let onlyHigh: Set<String> = ["cholesterol", "ldl", "nonhdl", "triglycerides", "cholesterol.ratio", "hba1c", "crp", "psa", "cea", "afp", "ca125", "ca199"]
    private static let onlyLow: Set<String> = ["hdl", "egfr"]
    private static func sensible(_ limits: Limits, _ known: BodyTest?, unit: String) -> Limits {
        guard let known, limits.found else { return limits }
        var kept: Limits = limits
        if onlyLow.contains(known.id) { kept.high = nil }
        if onlyHigh.contains(known.id), kept.high == nil { kept.low = nil }
        // A range three times away from the usual one was printed for another unit or another test.
        if let factor = known.factor(unit) {
            func far(_ edge: Double?, _ usual: Double?) -> Bool {
                guard let edge, let usual, edge > 0, usual > 0 else { return false }
                let times: Double = edge * factor / usual
                return times > 3 || times < 1.0 / 3
            }
            if far(kept.high, known.high) || far(kept.low, known.low) { return Limits() }
        }
        return kept
    }

    // MARK: One result

    private struct Reading {
        var result: HealthResult
        /// The report put a star beside the value.
        var starred = false
    }
    private static let unitHalves: Set<String> = ["mmol", "umol", "nmol", "pmol", "u", "iu", "miu", "uiu", "mu", "meq", "g", "mg", "ug", "ng", "pg", "ml", "x", "giga", "tera", "per", "/"]
    /// The lab's own "H" or "L". A single letter counts only as a capital, and never as the end of a unit, "mmol L".
    private static func mark(_ tokens: [String], words: Bool) -> String? {
        var found: Set<String> = []
        for (index, token) in tokens.enumerated() {
            guard let printed = flag(token) else { continue }
            let bare: String = token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]*,;"))
            if bare.count <= 2, bare.range(of: "[a-z]", options: .regularExpression) != nil { continue }
            // A Chinese word is a word however short it is: "偏高 >6.2" names its range.
            let spelled: Bool = bare.count > 2 || has(#"\p{Han}"#, bare)
            if spelled, !words { continue }
            if index > 0, unitHalves.contains(tokens[index - 1].lowercased()) { continue }
            found.insert(printed)
        }
        return found.count == 1 ? found.first : nil
    }
    private static func tokens(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }

    static func result(_ raw: String, sex: Sex? = nil) -> HealthResult? { reading(clean(raw), sex: sex)?.result }

    private static func reading(_ text: String, sex: Sex?) -> Reading? {
        guard var parts = Self.parts(text) else { return nil }
        let line = text as NSString
        // A figure in the name, "Alpha 1 antitrypsin 1.2 g/L", isn't the value.
        while parts.free.count > 1 {
            let one: Int = NSMaxRange(parts.free[0].place), two: Int = parts.free[1].place.location
            let between: String = part(line, one, two)
            guard !parts.bands.contains(where: { $0.place.location < two }), unit(in: between).isEmpty, quality(between) == 0, has(#"\p{L}{4,}"#, between),
                  !unit(in: part(line, NSMaxRange(parts.free[1].place), line.length)).isEmpty else { break }
            parts.free.removeFirst()
        }
        let (bands, follows) = labelled(text, parts)
        let start: Int = min(parts.free[0].place.location, bands.first?.place.location ?? Int.max)
        var label: String = line.substring(to: start).trimmingCharacters(in: .whitespaces)
        var printed: String? = nil
        var names: [String] = tokens(label)
        while names.count > 1, names.last == "*" { names.removeLast() }
        if names.count > 1, let last = names.last, let found = mark([last], words: true) { printed = found; names.removeLast() }
        label = names.joined(separator: " ")
        let known: BodyTest? = test(named: label)

        // Which figure is the value, and which ranges are about it.
        let places: [Int] = (parts.free.map(\.place.location) + bands.map(\.place.location)).sorted()
        func unitOf(_ amount: Amount) -> String {
            let end: Int = NSMaxRange(amount.place)
            let next: Int = places.first { $0 >= end } ?? line.length
            return unit(in: part(line, end, next).components(separatedBy: seam).first ?? "")
        }
        var chosen: Amount = parts.free[0]
        var about: [Band] = bands
        var doubt = false
        let others: [Amount] = Array(parts.free.dropFirst())
        if let second = others.first {
            let own: [Band] = bands.filter { $0.place.location < second.place.location }
            if !own.isEmpty {
                about = own
            } else if !unitOf(chosen).isEmpty, !unitOf(second).isEmpty, unitOf(chosen) != unitOf(second), let all = limits(bands, sex: sex), all.found {
                // "55 %  3.9 ×10⁹/L  2.0 - 7.5": the range goes with one of the two.
                let end: Int = bands.last.map { NSMaxRange($0.place) } ?? line.length
                let rangeUnit: String = unit(in: part(line, end, line.length))
                if !rangeUnit.isEmpty, rangeUnit == unitOf(second), rangeUnit != unitOf(chosen) { chosen = second }
                else if rangeUnit.isEmpty || rangeUnit != unitOf(chosen) {
                    if !all.hold(chosen.figure), all.hold(second.figure) { chosen = second }
                    else if !all.hold(chosen.figure) { doubt = true }
                }
            }
        }
        let end: Int = NSMaxRange(chosen.place)
        let seamPlace: Int = line.range(of: seam).location
        let stop: Int = seamPlace == NSNotFound ? line.length : max(seamPlace, end)
        let tail: String = part(line, end, stop)
        var measure: String = unitOf(chosen)
        if measure.isEmpty { measure = unit(in: tail) }
        // Some labs print it after the name: "Glucose (mmol/L)".
        if measure.isEmpty { measure = unit(in: label) }

        // The lab's own mark.
        let beside: String = part(line, end, min(places.first { $0 >= end } ?? stop, stop))
        let nextBand: Band? = bands.first { $0.place.location >= end }
        let starred: Bool = tokens(beside).first == "*"
        if printed == nil { printed = mark(tokens(tail), words: false) }
        if printed == nil, follows || (nextBand?.tier ?? 0) == 0 { printed = mark(tokens(beside), words: true) }
        if printed == nil, let last = bands.last(where: { NSMaxRange($0.place) <= stop }), !(follows && last.tier != 0) {
            printed = mark(tokens(part(line, NSMaxRange(last.place), stop)), words: true)
        }

        let value: Double = chosen.figure
        let all: Limits? = limits(about, sex: sex)
        let range: Limits = sensible(all ?? Limits(), known, unit: measure)
        var result = HealthResult(name: label.trimmingCharacters(in: CharacterSet(charactersIn: " :*-.,")), value: value, unit: measure, low: range.low, high: range.high,
                                  open: range.open && (range.low == nil || range.high == nil) ? true : nil, mark: printed)
        if let high = result.high, high > 0, value > high * 60 { return nil }
        if let known { result.test = known.id }
        // The usual range stands in where none was printed. Where one was, but it couldn't be made out, it may say "in range"
        // and no more than that.
        if all != nil {
            result.fillUsualRange()
            if !about.isEmpty, result.usual == true, result.reading != 0 { doubt = true }
        }
        if let side = result.byFigures {
            let said: Int? = printed.map { $0 == "high" ? 1 : -1 }
            if let said { doubt = said != side }
            else if side == 0 { doubt = starred }
            else if !starred {
                if others.contains(where: { range.hold($0.figure) && (unitOf($0).isEmpty || unitOf($0) == measure) }) { doubt = true }
                if about.contains(where: { $0.tier >= 0 && ($0.sex == nil || $0.sex == sex) && $0.holds(value) }), range.found { doubt = true }
                // 51 for 5.1: the point got lost.
                if side > 0, chosen.whole, let high = range.high, value >= high * 5, range.hold(value / 10) || range.hold(value / 100) { doubt = true }
            }
        }
        if doubt { result.doubt = true }
        guard known == nil else { return Reading(result: result, starred: starred) }
        // A test YueJi doesn't know still counts when the report says all there is to know about it.
        let said: [String] = words(label)
        guard !parts.least, !measure.isEmpty, result.low != nil || result.high != nil, (1...7).contains(said.count), said.contains(where: { $0.count > 1 }),
              !said.contains(where: { sentence.contains($0) }), result.name.count <= 80 else { return nil }
        return Reading(result: result, starred: starred)
    }

    /// "Blood pressure 128/82" is two results.
    static func pressure(_ raw: String) -> [HealthResult] {
        guard has(#"\b(?:blood pressure|bp|tekanan darah)\b|血压"#, raw), let match = find(#"(?<!\d)(\d{2,3})\s*/\s*(\d{2,3})(?![\d/])"#, raw).first else { return [] }
        let line = raw as NSString
        guard let upper = amount(line.substring(with: match.range(at: 1))), let lower = amount(line.substring(with: match.range(at: 2))),
              (60...260).contains(upper), (30...160).contains(lower), upper > lower else { return [] }
        var pair: [HealthResult] = [HealthResult(test: "pressure.high", name: "Systolic", value: upper, unit: "mmHg"),
                                    HealthResult(test: "pressure.low", name: "Diastolic", value: lower, unit: "mmHg")]
        for index in pair.indices { pair[index].fillUsualRange() }
        return pair
    }

    // MARK: A whole report

    /// Words a line may hold and still only go on with the range of the result beside it.
    private static let rangeWords: Set<String> = ["mmol", "umol", "nmol", "pmol", "mol", "l", "dl", "ml", "ul", "g", "mg", "ug", "ng", "pg", "kg", "m2", "u", "iu", "miu", "uiu", "mu", "meq", "giga", "tera", "fl", "mm", "hr", "min",
        "adult", "adults", "dewasa", "range", "value", "values", "level", "levels", "to", "near", "non", "pre", "and", "or", "of", "for", "with", "in", "the", "status", "category"]
    /// "Borderline: 5.2 - 6.2" under or over a result is part of its range, not a result.
    private static func continues(_ text: String) -> (bands: [Band], bare: Bool)? {
        let found: [Band] = bands(in: text)
        guard !found.isEmpty, text.count <= 120 else { return nil }
        for match in find(number, text) where !found.contains(where: { NSIntersectionRange($0.place, match.range).length > 0 }) { return nil }
        var rest: String = text
        for band in found.reversed() { rest = (rest as NSString).replacingCharacters(in: band.place, with: " ") }
        let left: [String] = words(rest)
        guard left.allSatisfy({ rangeWords.contains($0) || quality($0) != 0 || sexed($0) != nil }) else { return nil }
        let (named, _) = labelled(text, Parts(free: [], bands: found))
        return (named, named.allSatisfy { $0.tier == 0 && $0.sex == nil })
    }
    private static func bandsAbout(_ text: String) -> [Band] { parts(text).map { labelled(text, $0).bands } ?? [] }
    /// Ranges for men and women stand on most reports; the report also says whom it is about. It is used here and not kept.
    static func sex(_ lines: [String]) -> Sex? {
        let word = #"(female|male|perempuan|lelaki|wanita|f|m|女|男)(?!\p{L})"#
        let patterns: [String] = [#"(?:\b(?:sex|gender|jantina)\b|性别)[^\p{L}\d]{0,12}"# + word,
                                  #"\b(?:sex|gender|jantina)\s*/\s*(?:age|umur)[^\p{L}\d]{0,6}(?:\d+\s*(?:years?|yrs?|y|tahun)?[^\p{L}\d]{0,6})?"# + word,
                                  #"\b(?:age|umur)\s*/\s*(?:sex|gender|jantina)[^\p{L}\d]{0,6}\d*\s*(?:years?|yrs?|y|tahun)?[^\p{L}\d]{0,6}"# + word]
        var found: Set<String> = []
        for line in lines {
            for pattern in patterns {
                for match in find(pattern, line) {
                    let said: String = (line as NSString).substring(with: match.range(at: 1)).lowercased()
                    found.insert(["female", "perempuan", "wanita", "f", "女"].contains(said) ? "f" : "m")
                }
            }
        }
        guard found.count == 1 else { return nil }
        return found.contains("f") ? .female : .male
    }
    private static func key(_ result: HealthResult) -> String { result.test.isEmpty ? result.name.lowercased() : result.test }

    static func read(_ lines: [String], now: Date = Date()) -> Draft {
        var draft = Draft()
        let sex: Sex? = Self.sex(lines)
        var inUrine = false
        /// A name alone on its line, whose figures come on the next.
        var waiting: String? = nil
        /// The result being read, and the lines that go on with its range.
        var current: (raw: String, more: [String])? = nil
        /// Lines of a range that stand above their result.
        var lead: [String] = []
        var starred: Set<String> = []
        func add(_ result: HealthResult) {
            guard !draft.results.contains(where: { key($0) == key(result) }) else { return }
            draft.results.append(result)
        }
        func finish() {
            guard let row = current else { return }
            current = nil
            let text: String = ([row.raw] + row.more).map(clean).joined(separator: " " + seam + " ")
            if let found = reading(text, sex: sex) {
                var result: HealthResult = found.result
                result.line = String(row.raw.trimmingCharacters(in: .whitespaces).prefix(200))
                if found.starred { starred.insert(result.id) }
                // Its whole range stood on other lines, so it might be another test's.
                if !row.more.isEmpty, bands(in: clean(row.raw)).isEmpty, result.isOutside, result.mark == nil { result.doubt = true }
                add(result)
            } else if !unit(in: clean(row.raw)).isEmpty, row.raw.count <= 200 {
                draft.unread.append(row.raw)
            }
        }
        for raw in lines {
            let text: String = clean(raw)
            guard !text.isEmpty else { continue }
            let pair: [HealthResult] = pressure(raw)
            if !pair.isEmpty { finish(); pair.forEach(add); waiting = nil; lead = []; continue }
            if !inUrine, let more = continues(text), !(more.bare && waiting != nil) {
                let here: [Band] = current.map { bandsAbout(([$0.raw] + $0.more).map(clean).joined(separator: " " + seam + " ")) } ?? []
                let again: Bool = more.bands.contains { band in
                    here.contains { ($0.tier > 0 && band.tier > 0 && $0.sex == band.sex) || ($0.sex != nil && $0.sex == band.sex && $0.tier == band.tier) }
                }
                // A result with its own plain range needs nothing more: this is the start of the next one's.
                let complete: Bool = here.contains { $0.tier == 0 && $0.sex == nil } && !more.bands.contains { $0.tier < 0 }
                if let row = current, row.more.count < 6, !again, !complete { current = (row.raw, row.more + [raw]) }
                else if !more.bare, lead.count < 6 { lead.append(raw) }
                continue
            }
            finish()
            if parts(text) == nil {
                if has(urine, text) { inUrine = true } else if has(heading, text), !has(answer, text) { inUrine = false }
                waiting = test(named: text) == nil ? nil : text
                if waiting == nil { lead = [] }
                continue
            }
            let name: String? = waiting
            waiting = nil
            let above: [String] = lead
            lead = []
            if has(urine, text) || inUrine { continue }
            var line: String = raw
            if let name, has(#"^\s*(?:[hl*]\s+)?[<>]?\s*\d"#, text) { line = name + "  " + raw }
            let own: Bool = bandsAbout(clean(line)).contains { $0.tier == 0 && $0.sex == nil }
            current = (line, own ? [] : above)
        }
        finish()
        // A lab that marks what is outside marks all of it. And a range that isn't the report's own proves nothing, except
        // for weight and blood pressure, where reports seldom print one.
        let marks: Bool = !starred.isEmpty || draft.results.contains { $0.mark != nil }
        for index in draft.results.indices {
            let result: HealthResult = draft.results[index]
            guard let side = result.byFigures, side != 0, result.mark == nil, !starred.contains(result.id) else { continue }
            if marks || (result.usual == true && result.known?.area != .body) { draft.results[index].doubt = true }
        }
        draft.date = date(lines, now: now)
        draft.place = place(lines)
        return draft
    }
    /// A picture is read twice, at two sizes. A figure must come out the same both times, and so must the range of one that
    /// is outside it.
    static func compare(_ draft: inout Draft, with second: Draft) {
        for index in draft.results.indices {
            let one: HealthResult = draft.results[index]
            let two: HealthResult? = second.results.first { key($0) == key(one) }
            if let two, two.value != one.value { draft.results[index].doubt = true }
            guard one.isOutside, one.mark == nil else { continue }
            if two == nil || two?.low != one.low || two?.high != one.high { draft.results[index].doubt = true }
        }
    }
    static func draft(pdf data: Data, password: String? = nil) throws -> Draft {
        let first: (lines: [String], pictures: Bool) = try pages(pdf: data, password: password, scale: 1)
        var draft: Draft = read(first.lines)
        if first.pictures { compare(&draft, with: read(try pages(pdf: data, password: password, scale: 0.7).lines)) }
        return draft
    }
    static func draft(photos: [Data]) throws -> Draft {
        var draft: Draft = read(try photos.flatMap { try lines(photo: $0) })
        compare(&draft, with: read(try photos.flatMap { try lines(photo: $0, longest: 2_200) }))
        return draft
    }
    /// The day the blood was taken, or else another day on the report that isn't a birthday.
    static func date(_ lines: [String], now: Date = Date()) -> Date? {
        let formats: [(String, [String])] = [
            (#"\b\d{1,2}[/.-]\d{1,2}[/.-]\d{4}\b"#, ["d/M/yyyy"]), (#"\b\d{4}[/.-]\d{1,2}[/.-]\d{1,2}\b"#, ["yyyy/M/d"]),
            (#"\b\d{1,2}[ /.-]?[a-z]{3,9}[ /.,-]*\d{4}\b"#, ["d/MMM/yyyy", "d/MMMM/yyyy"]),
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = .app; formatter.timeZone = Calendar.app.timeZone; formatter.isLenient = false
        let earliest: Date = now.addingTimeInterval(-40 * 366 * 86_400)
        var best: (rank: Int, date: Date)? = nil
        for line in lines {
            guard !has(#"\b(?:birth|dob|d\.o\.b|lahir|print(?:ed)?)\b|出生"#, line) else { continue }
            let rank: Int = has(#"collect|sampl|taken|drawn|diambil|采样|采集"#, line) ? 3 : has(#"receiv|request|regist|visit"#, line) ? 2 : has(#"date|tarikh|report|日期"#, line) ? 1 : 0
            for (pattern, shapes) in formats {
                guard let match = find(pattern, line).first else { continue }
                var words: String = (line as NSString).substring(with: match.range)
                words = swap(words, #"[ .,-]+"#, "/")
                words = swap(words, #"(\d)([a-z])"#, "$1/$2"); words = swap(words, #"([a-z])(\d)"#, "$1/$2")
                for shape in shapes {
                    formatter.dateFormat = shape
                    guard let day = formatter.date(from: words), day <= now, day >= earliest else { continue }
                    if let best, best.rank >= rank { break }
                    best = (rank, day)
                    break
                }
            }
        }
        return best?.date
    }
    static func place(_ lines: [String]) -> String {
        for line in lines.prefix(15) {
            let text: String = line.trimmingCharacters(in: .whitespaces)
            guard text.count <= 60, !has(#"\d|[:@]|www"#, text), has(#"\b(?:lab|labs|laborator\w*|makmal|clinic|klinik|hospital|medical cent\w+|patholog\w*|diagnostic\w*|healthcare)\b|医院|诊所"#, text) else { continue }
            return text
        }
        return ""
    }

    // MARK: Pages

    /// Words that stand on the same height are one line of the table, left to right.
    static func rows(_ pieces: [Piece]) -> [String] {
        var rows: [(y: Double, height: Double, pieces: [Piece])] = []
        for piece in pieces.sorted(by: { $0.y < $1.y }) {
            if let last = rows.last, abs(piece.y - last.y) < 0.5 * min(piece.height, last.height) { rows[rows.count - 1].pieces.append(piece) }
            else { rows.append((piece.y, piece.height, [piece])) }
        }
        return rows.map { row in row.pieces.sorted { $0.x < $1.x }.map(\.text).joined(separator: "  ") }
    }
    private static func pieces(_ page: PDFPage) -> [Piece] {
        let box: CGRect = page.bounds(for: .mediaBox)
        let lines: [PDFSelection] = page.selection(for: box)?.selectionsByLine() ?? []
        return lines.compactMap { line in
            let text: String = (line.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let bounds: CGRect = line.bounds(for: page)
            guard !text.isEmpty, bounds.height > 0 else { return nil }
            return Piece(text: text, x: Double(bounds.minX), y: Double(box.maxY - bounds.midY), height: Double(bounds.height))
        }
    }
    /// A piece of text in a picture with the line its top runs along, all in pixels from the top left.
    struct Slanted: Sendable {
        let text: String
        let left: CGPoint
        let right: CGPoint
        let height: Double
    }
    /// Turns a photo that was held at an angle straight, or the range of one row would stand beside the value of the next.
    static func straight(_ found: [Slanted]) -> [Piece] {
        // How much the lines drop for each step to the right; long ones say it best.
        let slopes: [(slope: Double, weight: Double)] = found.compactMap { item in
            let width: Double = Double(item.right.x - item.left.x)
            guard width > item.height * 3 else { return nil }
            return (Double(item.right.y - item.left.y) / width, width)
        }.sorted { $0.slope < $1.slope }
        let half: Double = slopes.reduce(0) { $0 + $1.weight } / 2
        var passed = 0.0
        var slope = 0.0
        for item in slopes {
            passed += item.weight
            slope = item.slope
            if passed >= half { break }
        }
        if abs(slope) > 0.35 { slope = 0 }
        return found.map { item in
            let middle: Double = Double(item.left.y + item.right.y) / 2 + item.height / 2
            let centre: Double = Double(item.left.x + item.right.x) / 2
            return Piece(text: item.text, x: Double(item.left.x), y: middle - slope * centre, height: item.height)
        }
    }
    static func recognize(_ image: CGImage) throws -> [String] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let width: CGFloat = CGFloat(image.width), height: CGFloat = CGFloat(image.height)
        func pixel(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * width, y: (1 - point.y) * height) }
        let found: [Slanted] = (request.results ?? []).compactMap { item in
            guard let words = item.topCandidates(1).first else { return nil }
            let top: CGPoint = pixel(item.topLeft), bottom: CGPoint = pixel(item.bottomLeft)
            let tall: Double = Double(hypot(bottom.x - top.x, bottom.y - top.y))
            return Slanted(text: words.string, left: top, right: pixel(item.topRight), height: max(tall, 1))
        }
        return rows(straight(found))
    }
    private static func resized(_ image: CGImage, _ scale: CGFloat) -> CGImage {
        guard scale < 1 else { return image }
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let small: UIImage = UIGraphicsImageRenderer(size: size, format: format).image { _ in UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size)) }
        return small.cgImage ?? image
    }
    /// Every line of a PDF, and whether any page was only a picture, which is read like a photo.
    private static func pages(pdf data: Data, password: String?, scale: CGFloat) throws -> (lines: [String], pictures: Bool) {
        guard data.count <= 20_000_000, let document = PDFDocument(data: data) else { throw HealthReadFailure.unreadable }
        if document.isLocked {
            guard let password else { throw HealthReadFailure.locked }
            guard document.unlock(withPassword: password) else { throw HealthReadFailure.wrongPassword }
        }
        guard (1...30).contains(document.pageCount) else { throw HealthReadFailure.unreadable }
        var lines: [String] = []
        var pictures = false
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            if page.rotation == 0, page.numberOfCharacters >= 40 { lines.append(contentsOf: rows(pieces(page))) }
            else {
                pictures = true
                lines.append(contentsOf: try recognize(resized(TNGStatementReader.render(page, orientation: .up), scale)))
            }
        }
        return (lines, pictures)
    }
    static func lines(pdf data: Data, password: String? = nil) throws -> [String] { try pages(pdf: data, password: password, scale: 1).lines }
    static func lines(photo data: Data, longest: CGFloat = 3_000) throws -> [String] {
        guard data.count <= 40_000_000, let image = UIImage(data: data) else { throw HealthReadFailure.unreadable }
        let side: CGFloat = max(image.size.width, image.size.height, 1)
        let scale: CGFloat = min(1, longest / side)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        // Drawing it also turns a photo taken sideways the right way up.
        let upright: UIImage = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let picture = upright.cgImage else { throw HealthReadFailure.unreadable }
        return try recognize(picture)
    }
}

// MARK: - The iPhone's AI

/// The AI puts results into words and reads lines the rules can't. It never decides a figure, a range or the score.
enum HealthAI {
    /// What it is told: results only, never a name, an identity card number or the clinic.
    static func facts(_ report: HealthReport, in data: HealthData) -> String {
        let score = HealthScore(report)
        var lines: [String] = []
        for result in score.outside {
            var line: String = result.title + ": " + result.figure + (result.unit.isEmpty ? "" : " " + result.unit)
            line += ", " + (result.level?.words(above: (result.side ?? 1) > 0) ?? "")
            if !result.rangeText.isEmpty { line += " (" + result.rangeText + ")" }
            if let before = data.earlier(result, than: report) { line += "; " + tr("上次", "last time", "sebelum ini") + " " + HealthResult.figure(before.value) }
            lines.append(line)
        }
        let fine: [String] = report.results.filter { $0.level == .inRange }.map(\.title)
        var text: String = lines.isEmpty ? "Outside the range: none" : "Outside the range:\n" + lines.joined(separator: "\n")
        if !fine.isEmpty { text += "\nIn range: " + fine.joined(separator: ", ") }
        return String(text.prefix(3_500))
    }
    /// Kept only if it stays with the facts: no figure with a unit or a decimal that isn't among them, no name for an
    /// illness, nothing about doses.
    static func allowed(_ text: String, facts: String) -> Bool {
        let banned = #"diagnos|cancer|tumou?r|\byou have (?:diabetes|hypertension|anaemia|anemia)|\bdos(?:e|age)|stop taking|\d\s*mg\b|诊断|癌|肿瘤|剂量|停药|kanser|dos ubat|berhenti mengambil"#
        guard text.range(of: banned, options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)?"#) else { return false }
        func numbers(_ source: String) -> [String] {
            let line = source as NSString
            return regex.matches(in: source, range: NSRange(location: 0, length: line.length)).map { line.substring(with: $0.range) }
        }
        // Nothing that is in range may be called high or low.
        let fine: [String] = facts.components(separatedBy: "\nIn range: ").dropFirst().last?.components(separatedBy: ", ") ?? []
        let outside: [String] = facts.components(separatedBy: "\n").filter { !$0.hasPrefix("In range") }.compactMap { line in
            line.contains(": ") ? line.components(separatedBy: ": ").first : nil
        }
        let wrong = #"\b(?:high|higher|low|lower|raised|elevated|abnormal|tinggi|rendah|tidak normal)\b|偏高|偏低|略高|略低|过高|过低|异常|不正常"#
        for sentence in text.components(separatedBy: CharacterSet(charactersIn: ".!?。！？;；\n")) {
            guard sentence.range(of: wrong, options: [.regularExpression, .caseInsensitive]) != nil, fine.contains(where: { sentence.localizedCaseInsensitiveContains($0) }),
                  !outside.contains(where: { sentence.localizedCaseInsensitiveContains($0) }) else { continue }
            return false
        }
        let known: Set<String> = Set(numbers(facts))
        // Everyday advice: minutes, glasses, times a week, months.
        let everyday: Set<String> = ["1", "2", "3", "4", "5", "6", "7", "8", "10", "15", "20", "30", "45", "60", "150"]
        return numbers(text).allSatisfy { known.contains($0) || everyday.contains($0) }
    }
    static func accepted(summary: String, suggestions: [String], facts: String) -> (summary: String, suggestions: [String])? {
        let words: String = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, words.count <= 900, allowed(words, facts: facts) else { return nil }
        let kept: [String] = suggestions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 300 && allowed($0, facts: facts) }
        return (words, Array(kept.prefix(5)))
    }
    /// Rows the AI found in lines the rules left: each must be on one of those lines, name and value both.
    static func grounded(_ rows: [[String]], lines: [String]) -> [HealthResult] {
        var found: [HealthResult] = []
        for row in rows where row.count == 4 {
            let name: String = row[0].trimmingCharacters(in: .whitespaces), value: String = row[1].trimmingCharacters(in: .whitespaces)
            guard name.count >= 2, !value.isEmpty, let line = lines.first(where: { $0.localizedCaseInsensitiveContains(name) && $0.contains(value) }) else { continue }
            guard row[2].isEmpty || line.localizedCaseInsensitiveContains(row[2]), row[3].isEmpty || line.contains(row[3]) else { continue }
            guard var result = HealthReader.result([name, value, row[2], row[3]].joined(separator: "  ")), result.reading != nil else { continue }
            // The rules couldn't read this line, so nothing is called high or low on the AI's word alone.
            if result.isOutside { result.doubt = true }
            result.line = String(line.trimmingCharacters(in: .whitespaces).prefix(200))
            found.append(result)
        }
        return found
    }
}

// MARK: - Where it is kept

/// Body checks are kept in a file of their own beside the ledger: never in the ledger itself, so cloud sync never sends
/// them. Backups carry them.
@MainActor final class BodyHealthStore: ObservableObject {
    static let shared = BodyHealthStore()
    @Published private(set) var data = HealthData()
    private var folder = ""
    private init() {}

    nonisolated static func url(_ folder: String) -> URL {
        let name: String = String(folder.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(100))
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BodyHealth", isDirectory: true).appendingPathComponent((name.isEmpty ? "ledger" : name) + ".json")
    }
    /// Nothing kept yet is nil; a file that can't be read throws, so it is never taken for an empty one and overwritten.
    nonisolated static func read(_ folder: String) throws -> HealthData? {
        let file: URL = url(folder)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HealthData.self, from: Data(contentsOf: file))
    }
    nonisolated static func write(_ data: HealthData, _ folder: String) throws {
        guard data.isValid else { throw reviewError("请检查名称和数字。", "Check the names and figures.", "Semak nama dan angka.") }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        let file: URL = url(folder)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(data).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func load() {
        folder = LocalStore.shared.folder.lastPathComponent
        let fresh: HealthData = (try? Self.read(folder)) ?? HealthData()
        if fresh != data { data = fresh }
    }
    /// Saves first, then shows: what is on the screen is always what is kept.
    func change(_ action: (inout HealthData) -> Void) throws {
        let place: String = LocalStore.shared.folder.lastPathComponent
        var next: HealthData = try Self.read(place) ?? HealthData()
        action(&next)
        try Self.write(next, place)
        folder = place
        data = next
        AutoBackup.ledgerDidChange()
        Task { await HealthReminders.sync() }
    }
    /// For previews: shown, never kept.
    func show(_ sample: HealthData) { data = sample }
}

// MARK: - Reminders

/// Body checks lie years apart, so their dates always carry the year: "5 Nov 2026".
func healthDay(_ date: Date) -> String {
    date.appFormatted(Date.FormatStyle().day().month(.abbreviated).year())
}

/// A month before the next body check, on its day, and once more a month later if no new report has come.
enum HealthReminders {
    static let prefix = "yueji.bodycheck."
    static let hour = 9
    struct Planned: Equatable {
        let identifier: String
        let fire: Date
        let components: DateComponents
        let title: String
        let body: String
    }
    static func plan(_ data: HealthData, now: Date = Date(), calendar: Calendar = .app) -> [Planned] {
        guard let due = data.nextCheck(calendar: calendar) else { return [] }
        let date: String = healthDay(due)
        var result: [Planned] = []
        for (name, days) in [("before", -30), ("day", 0), ("after", 30)] {
            guard let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: due)),
                  let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now else { continue }
            let body: String
            switch name {
            case "before": body = tr("下次体检在 \(date) 左右，可以先预约诊所。", LocalizedPhrase("Your next body check is around \(date). It's a good time to book a clinic."), "Pemeriksaan badan seterusnya sekitar \(date). Masa yang sesuai untuk menempah klinik.")
            case "day": body = tr("该去体检了。拿到报告后，加进月记看看有什么变化。", "It's time for your body check. Add the report to YueJi to see what changed.", "Sudah tiba masa pemeriksaan badan. Tambah laporan ke YueJi untuk melihat perubahan.")
            default: body = tr("体检已过了一个月。去过了就把报告加进来，还没去就约个时间。", "Your body check was due a month ago. Add the report if you have been, or book a day.", "Pemeriksaan badan anda sepatutnya sebulan lalu. Tambah laporan jika sudah pergi, atau tempah satu hari.")
            }
            result.append(Planned(identifier: prefix + name, fire: fire, components: calendar.triggerComponents(for: fire),
                                  title: tr("月记 · 体检提醒", "YueJi · Body check", "YueJi · Pemeriksaan badan"), body: body))
        }
        return result
    }
    static func sync(now: Date = Date()) async {
        // A file that can't be read just now leaves the reminders as they are.
        let kept: HealthData
        do { kept = try BodyHealthStore.read(LocalStore.shared.folder.lastPathComponent) ?? HealthData() } catch { return }
        await schedule(plan(kept, now: now), prefix: prefix, kind: "bodyHealth")
    }
    /// Brings the pending reminders with this prefix in step with the wanted ones; a tap opens the page of that kind.
    static func schedule(_ wanted: [Planned], prefix: String, kind: String) async {
        let center = UNUserNotificationCenter.current()
        let names: Set<String> = Set(wanted.map(\.identifier))
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        let stale: [String] = pending.map(\.identifier).filter { !names.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        for item in wanted {
            if let old = pending.first(where: { $0.identifier == item.identifier }), old.content.body == item.body,
               let trigger = old.trigger as? UNCalendarNotificationTrigger, trigger.dateComponents == item.components { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = String(prefix.dropLast())
            content.userInfo = ["recordID": kind, "recordKind": kind]
            try? await center.add(UNNotificationRequest(identifier: item.identifier, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: item.components, repeats: false)))
        }
    }
}
