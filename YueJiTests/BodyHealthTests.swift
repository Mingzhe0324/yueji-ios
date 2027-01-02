import XCTest
@testable import YueJi

/// Body checks: what is read from a report, how it is judged, and when the next one is due. Every figure here is made up.
final class BodyHealthTests: XCTestCase {
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }
    private func check(_ line: String, _ test: String, _ value: Double, _ unit: String, _ low: Double?, _ high: Double?, file: StaticString = #filePath, at place: UInt = #line) {
        guard let result = HealthReader.result(line) else { return XCTFail("Not read: " + line, file: file, line: place) }
        XCTAssertEqual(result.test, test, line, file: file, line: place)
        XCTAssertEqual(result.value, value, accuracy: 0.0001, line, file: file, line: place)
        XCTAssertEqual(result.unit, unit, line, file: file, line: place)
        XCTAssertEqual(result.low, low, line, file: file, line: place)
        XCTAssertEqual(result.high, high, line, file: file, line: place)
    }

    func testReadsTheLinesLabsPrint() {
        check("Haemoglobin (Hb)  148  g/L  130-180", "haemoglobin", 148, "g/L", 130, 180)
        check("Total White Cell Count  7.2  x10^9/L  4.0 - 11.0", "whitecells", 7.2, "×10⁹/L", 4, 11)
        check("WBC  7.2  10³/µL  4.0-11.0", "whitecells", 7.2, "×10⁹/L", 4, 11)
        check("RBC 4.9 10^6/uL 4.5-5.5", "redcells", 4.9, "×10¹²/L", 4.5, 5.5)
        check("Glucose, Fasting  5.9  mmol/L  3.9 - 6.0", "glucose.fasting", 5.9, "mmol/L", 3.9, 6)
        check("Glucose (mmol/L)  5.9  3.9 - 6.0", "glucose", 5.9, "mmol/L", 3.9, 6)
        check("HbA1c (NGSP)  5.9  %  < 5.7", "hba1c", 5.9, "%", nil, 5.7)
        check("LDL-Cholesterol (calculated) 4.2 mmol/L <3.4", "ldl", 4.2, "mmol/L", nil, 3.4)
        check("Non-HDL Cholesterol 5.1 mmol/L <= 3.8", "nonhdl", 5.1, "mmol/L", nil, 3.8)
        check("Total Cholesterol/HDL Ratio 4.9  < 5.0", "cholesterol.ratio", 4.9, "", nil, 5)
        check("Kolesterol Jumlah / Total Cholesterol 5.0 mmol/L <5.2", "cholesterol", 5, "mmol/L", nil, 5.2)
        check("总胆固醇 Total Cholesterol 5.0 mmol/L <5.2", "cholesterol", 5, "mmol/L", nil, 5.2)
        check("Bilirubin, Direct 4 umol/L 0-5", "bilirubin.direct", 4, "µmol/L", 0, 5)
        check("eGFR (CKD-EPI) 96 mL/min/1.73m2 > 90", "egfr", 96, "mL/min", 90, nil)
        check("25-OH Vitamin D 42 nmol/L >75", "vitamind", 42, "nmol/L", 75, nil)
        check("CA 19-9 12.1 U/mL <37", "ca199", 12.1, "U/mL", nil, 37)
        check("CRP <0.5 mg/L <5.0", "crp", 0.5, "mg/L", nil, 5)
        check("Urea 5.2mmol/L 2.8-7.2", "urea", 5.2, "mmol/L", 2.8, 7.2)
        check("Platelets  H 462  x 10^9/L  150 - 410", "platelets", 462, "×10⁹/L", 150, 410)
        XCTAssertEqual(HealthReader.result("Platelets  H 462  x 10^9/L  150 - 410")?.mark, "high")
        // A test YueJi doesn't know is kept under its own name when the report says all about it.
        check("Amylase 55 U/L 28-100", "", 55, "U/L", 28, 100)
    }

    func testLeavesOutWhatIsNotAResult() {
        for line in ["Desirable LDL cholesterol below 3.4 mmol/L", "LDL target for high risk patients: < 1.8 mmol/L", "Diabetes >= 6.3 %  Pre-diabetes 5.7 - 6.2 %",
                     "Age: 34 Years  Sex: M", "Report Date: 12/03/2026 10:45", "Page 1 of 3", "Tel: 03-7782 1234", "LDL/HDL Ratio 3.2 <3.5"] {
            XCTAssertNil(HealthReader.result(line), line)
        }
        // Another test with a known name in it is never taken for that one.
        XCTAssertEqual(HealthReader.result("Estimated average glucose 6.8 mmol/L 4.0-7.0")?.test, "")
        XCTAssertEqual(HealthReader.result("转铁蛋白 2.5 g/L 2.0-3.6")?.test, "")
        // Ranges for men and women: nobody knows which applies, so neither is used.
        let uric = HealthReader.result("Uric acid 470 umol/L Male: 200-430 Female: 140-360")
        XCTAssertEqual(uric?.value, 470)
        XCTAssertNil(uric?.low); XCTAssertNil(uric?.high); XCTAssertNil(uric?.level)
    }

    private let report: [String] = [
        "Contoh Diagnostic Laboratory", "Name: Test Person   DOB: 01/02/1990", "Collected: 05/11/2026 08:30", "Report Date: 07/11/2026",
        "GLUCOSE", "Glucose, Fasting  5.9  mmol/L  3.9 - 6.0", "HbA1c  6.0  %  < 5.7",
        "LIPID PROFILE", "Total Cholesterol  6.4  mmol/L  < 5.2", "HDL Cholesterol  1.3  mmol/L  > 1.0", "LDL Cholesterol  4.3  mmol/L  < 3.4", "Triglycerides  1.5  mmol/L  < 1.7",
        "LIVER FUNCTION TEST", "ALT (SGPT)  62  U/L  < 50", "Albumin", "44  g/L  35 - 50",
        "Blood Pressure: 128/82 mmHg",
        "URINE FEME", "Glucose  Negative", "RBC  2  /uL  0 - 5", "pH  6.0  5.0 - 8.0",
        "FULL BLOOD COUNT - HAEMATOLOGY", "Haemoglobin  14.2  g/dL  13.0 - 18.0",
    ]

    func testReadsAWholeReport() {
        let draft = HealthReader.read(report, now: day(2027, 1, 2))
        XCTAssertEqual(draft.results.map(\.test), ["glucose.fasting", "hba1c", "cholesterol", "hdl", "ldl", "triglycerides", "alt", "albumin", "pressure.high", "pressure.low", "haemoglobin"],
                       "A name and its figures on two lines are one result, and urine is never taken for blood")
        XCTAssertEqual(draft.date, day(2026, 11, 5), "The day the blood was taken, not the birthday or the day it was printed")
        XCTAssertEqual(draft.place, "Contoh Diagnostic Laboratory")
        XCTAssertEqual(draft.results.first { $0.test == "pressure.high" }?.usual, true, "No range was printed for it")
    }

    func testReadsDatesAsLabsWriteThem() {
        let now = day(2027, 1, 2)
        XCTAssertEqual(HealthReader.date(["Collection Date : 5 Nov 2026"], now: now), day(2026, 11, 5))
        XCTAssertEqual(HealthReader.date(["Collected 05-Nov-2026 08:30"], now: now), day(2026, 11, 5))
        XCTAssertEqual(HealthReader.date(["Reported 2026-11-07", "Sample taken 2026-11-05"], now: now), day(2026, 11, 5))
        XCTAssertNil(HealthReader.date(["Date of Birth 01/02/1990", "Collected 05/11/2031"], now: now), "Neither a birthday nor a day to come")
    }

    func testReadsAPDFWithItsColumns() throws {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let data: Data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let font: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11)]
            let table: [[String]] = [["Collected: 05/11/2026", "", "", ""], ["Glucose, Fasting", "7.4", "mmol/L", "3.9 - 6.0"], ["Sodium", "141", "mmol/L", "135 - 145"],
                                     ["LDL Cholesterol", "3.1", "mmol/L", "< 3.4"], ["Haemoglobin", "14.2", "g/dL", "13.0 - 18.0"]]
            for (row, cells) in table.enumerated() {
                for (column, text) in cells.enumerated() {
                    (text as NSString).draw(at: CGPoint(x: 40 + column * 130, y: 60 + row * 24), withAttributes: font)
                }
            }
        }
        let draft = HealthReader.read(try HealthReader.lines(pdf: data), now: day(2027, 1, 2))
        XCTAssertEqual(draft.results.map(\.test), ["glucose.fasting", "sodium", "ldl", "haemoglobin"])
        XCTAssertEqual(draft.results.map(\.value), [7.4, 141, 3.1, 14.2])
        XCTAssertEqual(draft.results.first?.high, 6)
        XCTAssertEqual(draft.date, day(2026, 11, 5))
        XCTAssertThrowsError(try HealthReader.lines(pdf: Data("no".utf8)))
    }

    func testAsksForThePasswordOfALockedPDF() throws {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextUserPassword as String: "test-pass", kCGPDFContextOwnerPassword as String: "test-pass"]
        let data: Data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format).pdfData { context in
            context.beginPage()
            ("Sodium    141    mmol/L    135 - 145    and some more words" as NSString).draw(at: CGPoint(x: 40, y: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 11)])
        }
        XCTAssertThrowsError(try HealthReader.lines(pdf: data)) { XCTAssertEqual($0 as? HealthReadFailure, .locked) }
        XCTAssertThrowsError(try HealthReader.lines(pdf: data, password: "wrong")) { XCTAssertEqual($0 as? HealthReadFailure, .wrongPassword) }
        XCTAssertEqual(HealthReader.read(try HealthReader.lines(pdf: data, password: "test-pass")).results.map(\.value), [141])
    }

    private func level(_ line: String) -> HealthLevel? { HealthReader.result(line)?.level }

    func testJudgesAgainstTheReportsOwnRange() {
        XCTAssertEqual(level("Glucose, Fasting 6.0 mmol/L 3.9-6.0"), .inRange)
        XCTAssertEqual(level("Glucose, Fasting 6.4 mmol/L 3.9-6.0"), .slight)
        XCTAssertEqual(level("Glucose, Fasting 7.4 mmol/L 3.9-6.0"), .clear)
        XCTAssertEqual(level("Glucose, Fasting 22 mmol/L 3.9-6.0"), .urgent)
        XCTAssertEqual(level("Glucose, Fasting 133 mg/dL 70-99"), .clear, "7.4 mmol/L, in the other unit")
        XCTAssertEqual(level("HbA1c 5.7 % <5.7"), .slight, "Below 5.7 leaves 5.7 itself outside")
        XCTAssertEqual(level("HbA1c 6.3 % <5.7"), .clear)
        XCTAssertEqual(level("Haemoglobin 120 g/L 130-180"), .slight)
        XCTAssertEqual(level("Haemoglobin 6.8 g/dL 13.0-18.0"), .urgent)
        XCTAssertEqual(level("Potassium 6.6 mmol/L 3.5-5.1"), .urgent)
        XCTAssertEqual(level("ALT 62 U/L <50"), .slight)
        XCTAssertEqual(level("ALT 140 U/L <50"), .clear)
        XCTAssertEqual(level("Urea 5.2 H mmol/L"), .slight, "The lab's own mark counts where no range is printed")
        XCTAssertEqual(level("eGFR 52 mL/min/1.73m2 >90"), .clear)
        XCTAssertEqual(level("BMI 24.6"), .slight)
        XCTAssertNil(level("Creatinine 88 umol/L"), "Men and women differ, so without a range it isn't scored")
        XCTAssertEqual(HealthReader.pressure("BP 184/95 mmHg").map(\.level), [.urgent, .clear])
        XCTAssertEqual(HealthReader.pressure("Blood pressure: 118/76").map(\.level), [.inRange, .inRange])
    }

    /// Results that are normal on paper and once came out "a little low" or "a little high".
    func testANormalResultIsNeverCalledAbnormal() {
        for line in ["Sodium 141 mmol / L 135 - 145", "Urea 5.2 mmol L 2.8-7.2", "Urea 5.2 mmol/I 2.8-7.2", "Neutrophils 55 % 3.9 x10^9/L 2.0 - 7.5", "Neutrophils 3.9 x10^9/L 55 % 2.0 - 7.5",
                     "Neutrophils 55 % 40 - 75 3.9 x10^9/L 2.0 - 7.5", "Total Cholesterol 5.0 mmol/L Desirable: <5.2 Borderline: 5.2 - 6.2 High: >6.2",
                     "Total Cholesterol 5.0 mmol/L <5.2 Desirable 5.2 - 6.2 Borderline >6.2 High", "Total Cholesterol 5.0 mmol/L Borderline: 5.2 - 6.2 High: >6.2",
                     "25-OH Vitamin D 92 nmol/L Deficient: <50 Insufficient: 50 - 75 Sufficient: >75", "25-OH Vitamin D 92 nmol/L Deficiency < 50 Insufficiency 50 - 75",
                     "HDL Cholesterol 1.4 mmol/L Low: <1.0 High: >1.5", "LDL Cholesterol 2.9 mmol/L Optimal < 2.6 Near optimal 2.6 - 3.3 Borderline high 3.4 - 4.1 High > 4.1",
                     "HbA1c 5.3 % Normal: <5.7 Prediabetes: 5.7 - 6.2 Diabetes: >=6.3", "eGFR 96 mL/min/1.73m2 Normal >90 Mild 60 - 89 Severe <30",
                     "Glucose, Fasting 5.1 mmol/L Adult >18 years: 3.9 - 6.0", "Creatinine* 88 umol/L 62 - 106", "总胆固醇 5.0 mmol/L 理想 <5.2 边缘 5.2-6.2 偏高 >6.2"] {
            guard let result = HealthReader.result(line) else { XCTFail("Not read: " + line); continue }
            XCTAssertEqual(result.level, .inRange, line + " → \(result.figure) \(result.rangeText)")
            XCTAssertNil(result.doubt, line)
        }
        XCTAssertEqual(HealthReader.result("Neutrophils 55 % 3.9 x10^9/L 2.0 - 7.5")?.value, 3.9)
        XCTAssertEqual(HealthReader.result("25-OH Vitamin D 92 nmol/L Deficient: <50 Insufficient: 50 - 75 Sufficient: >75")?.low, 75)
        XCTAssertEqual(HealthReader.result("LDL Cholesterol 2.9 mmol/L Optimal < 2.6 Near optimal 2.6 - 3.3 Borderline high 3.4 - 4.1 High > 4.1")?.high, 3.3)
    }

    func testWhatIsReallyOutsideStillIs() {
        XCTAssertEqual(level("Total Cholesterol 5.6 mmol/L Desirable: <5.2 Borderline: 5.2 - 6.2 High: >6.2"), .slight)
        XCTAssertEqual(level("Total Cholesterol 5.6 mmol/L Borderline: 5.2 - 6.2 High: >6.2"), .slight)
        XCTAssertEqual(level("25-OH Vitamin D 42 nmol/L Deficient: <50 Insufficient: 50 - 75 Sufficient: >75"), .slight)
        XCTAssertEqual(level("HDL Cholesterol 0.8 mmol/L Low: <1.0 High: >1.5"), .clear)
        XCTAssertEqual(level("Glucose, Fasting 6.4 High mmol/L 3.9 - 6.0"), .slight)
        XCTAssertEqual(HealthReader.result("Glucose, Fasting 6.4 mmol/L 3.9 - 6.0 H")?.mark, "high")
        XCTAssertEqual(HealthReader.result("Haemoglobin 120 L g/L 130 - 180")?.mark, "low")
        XCTAssertNil(HealthReader.result("Sodium 141 mmol / L 135 - 145")?.mark, "The end of a unit is no mark")
        XCTAssertEqual(level("总胆固醇 5.6 mmol/L 理想 <5.2 边缘 5.2-6.2 偏高 >6.2"), .slight)
        XCTAssertEqual(HealthReader.result("总胆固醇 5.6 mmol/L <5.2 偏高")?.mark, "high", "After the only range, it is the lab's mark")
    }

    /// What can't be trusted is asked about, not judged.
    func testWhatIsntClearIsLeftForThePersonToCheck() {
        for line in ["Potassium 42 mmol/L 3.5 - 5.1", "Glucose, Fasting 6.4 5.4 mmol/L 3.9 - 6.0", "Sodium 141 H mmol/L 135 - 145", "Sodium 141 * mmol/L 135 - 145", "Potassium 5.4 mmol/L 35 - 51"] {
            guard let result = HealthReader.result(line) else { XCTFail("Not read: " + line); continue }
            XCTAssertEqual(result.doubt, true, line)
            XCTAssertNil(result.level, line)
        }
        var result: HealthResult = HealthResult(test: "ldl", name: "LDL", value: 3.6, unit: "mmol/L", high: 3.4, doubt: true)
        XCTAssertNil(result.level)
        XCTAssertNil(HealthScore(HealthReport(date: Date(), results: [result, result, result])).score)
        result.doubt = nil
        XCTAssertEqual(result.level, .slight)
        result.mark = "normal"
        XCTAssertEqual(result.level, .inRange, "The paper has the last word")
        // Nothing read from a file counts as outside before someone has looked, unless the lab marked it.
        let draft = HealthReportDraft(HealthReader.read(["Sodium 141 mmol/L 135 - 145", "LDL Cholesterol 4.2 mmol/L <3.4"], now: day(2027, 1, 2)))
        XCTAssertEqual(draft.report.results.map(\.doubt), [nil, true])
        XCTAssertEqual(draft.report.results.last?.line, "LDL Cholesterol 4.2 mmol/L <3.4")
        let marked = HealthReportDraft(HealthReader.read(["LDL Cholesterol 4.2 H mmol/L <3.4"], now: day(2027, 1, 2)))
        XCTAssertEqual(marked.report.results.first?.level, .clear)
    }

    func testRangesThatStandOnLinesOfTheirOwn() {
        let men = ["Age: 34 Years  Sex: M", "Haemoglobin 148 g/L Male: 130 - 180", "Female: 120 - 160", "HDL Cholesterol 1.1 mmol/L", "Male: >1.0", "Female: >1.3"]
        let women = ["Sex / Age : F / 34", "Haemoglobin 122 g/L Male: 130 - 180", "Female: 120 - 160", "HDL Cholesterol 1.4 mmol/L", "Male: >1.0", "Female: >1.3"]
        let unknown = ["Haemoglobin 122 g/L Male: 130 - 180", "Female: 120 - 160"]
        XCTAssertEqual(HealthReader.read(men).results.map(\.level), [.inRange, .inRange])
        XCTAssertEqual(HealthReader.read(women).results.map(\.low), [120, 1.3])
        XCTAssertEqual(HealthReader.read(women).results.map(\.level), [.inRange, .inRange], "The men's range never judges a woman")
        XCTAssertEqual(HealthReader.read(unknown).results.map(\.level), [nil])
        // The range in three lines with the result beside the middle one.
        let middle = HealthReader.read(["LIPID PROFILE", "Desirable: <5.2", "Total Cholesterol 5.0 mmol/L Borderline: 5.2 - 6.2", "High: >6.2", "Desirable: <1.7", "Triglycerides 1.5 mmol/L Borderline: 1.7 - 2.2", "High: >2.2"])
        XCTAssertEqual(middle.results.map(\.test), ["cholesterol", "triglycerides"])
        XCTAssertEqual(middle.results.map(\.high), [5.2, 1.7])
        XCTAssertEqual(middle.results.map(\.level), [.inRange, .inRange])
    }

    func testAPictureIsReadTwice() {
        var draft = HealthReader.read(["Sodium 141 mmol/L 135 - 145", "LDL Cholesterol 4.2 mmol/L <3.4", "Urea 5.2 mmol/L 2.8 - 7.2"])
        HealthReader.compare(&draft, with: HealthReader.read(["Sodium 141 mmol/L 135 - 145", "LDL Cholesterol 4.2 mmol/L <8.4", "Urea 52 mmol/L 2.8 - 7.2"]))
        XCTAssertEqual(draft.results.map(\.doubt), [nil, true, true])
        // Held at an angle, the range of one row would stand beside the value of the next.
        func piece(_ text: String, _ x: Double, _ y: Double, _ width: Double) -> HealthReader.Slanted {
            HealthReader.Slanted(text: text, left: CGPoint(x: x, y: y + x * 0.05), right: CGPoint(x: x + width, y: y + (x + width) * 0.05), height: 20)
        }
        let rows: [String] = HealthReader.rows(HealthReader.straight([piece("Sodium serum", 50, 100, 200), piece("141 mmol/L", 500, 100, 160), piece("135 - 145", 900, 100, 150),
                                                                     piece("Potassium serum", 50, 145, 220), piece("4.1 mmol/L", 500, 145, 160), piece("3.5 - 5.1", 900, 145, 150)]))
        XCTAssertEqual(rows, ["Sodium serum  141 mmol/L  135 - 145", "Potassium serum  4.1 mmol/L  3.5 - 5.1"])
    }

    func testTheScoreIsPlainArithmetic() {
        let results: [HealthResult] = HealthReader.read(report, now: day(2027, 1, 2)).results
        let score = HealthScore(HealthReport(date: day(2026, 11, 5), results: results))
        XCTAssertEqual(score.judged, 11)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: score.parts.map { ($0.area, $0.score) }), [.sugar: 85, .heart: 70, .liver: 85, .body: 100, .blood: 100])
        XCTAssertEqual(score.parts.first?.area, .heart, "The weakest part comes first")
        XCTAssertEqual(score.outside.map(\.test), ["cholesterol", "ldl", "hba1c", "alt"], "The furthest outside comes first")
        XCTAssertEqual(score.score, 79, "88 on average, but something is clearly outside")
        XCTAssertEqual(HealthAdvice.list(score).map(\.topic), [.cholesterol, .sugar, .liver], "One piece of advice a topic")
        let few = HealthScore(HealthReport(date: Date(), results: Array(results.prefix(2))))
        XCTAssertNil(few.score, "Two results say too little")
        let fine = HealthScore(HealthReport(date: Date(), results: results.filter { $0.level == .inRange }))
        XCTAssertEqual(fine.score, 100)
        XCTAssertTrue(HealthAdvice.list(fine).isEmpty)
        var bad: [HealthResult] = results.filter { $0.level == .inRange }
        bad.append(HealthResult(test: "potassium", name: "Potassium", value: 6.8, unit: "mmol/L", low: 3.5, high: 5.1))
        XCTAssertEqual(HealthScore(HealthReport(date: Date(), results: bad)).score, 39, "No average hides a dangerous result")
    }

    func testEveryTestAndTopicHasItsWords() {
        XCTAssertEqual(Set(BodyTest.all.map(\.id)).count, BodyTest.all.count)
        let aliases: [String] = BodyTest.all.flatMap(\.aliases)
        XCTAssertEqual(Set(aliases).count, aliases.count, "One name can't stand for two tests")
        for test in BodyTest.all {
            XCTAssertFalse(test.name().isEmpty, test.id)
            for alias in test.aliases { XCTAssertEqual(HealthReader.test(named: HealthReader.clean(alias))?.id, test.id, alias) }
        }
        for topic in HealthTopic.allCases {
            for above in [true, false] {
                let words: (title: String, text: String) = HealthAdvice.advice(topic, above: above)
                XCTAssertFalse(words.title.isEmpty || words.text.isEmpty, topic.rawValue)
            }
        }
    }

    func testTheNextCheckIsCountedFromTheLastOne() {
        let calendar: Calendar = .app
        var data = HealthData()
        XCTAssertNil(data.nextCheck(), "Nothing to count from")
        XCTAssertTrue(HealthReminders.plan(data, now: day(2027, 1, 2)).isEmpty)
        data.plan.lastCheck = day(2025, 6, 10)
        XCTAssertEqual(data.nextCheck(), day(2027, 6, 10), "Every two years unless changed")
        data.save(HealthReport(date: day(2026, 11, 5)))
        XCTAssertEqual(data.nextCheck(), day(2028, 11, 5))
        data.plan.months = 36
        XCTAssertEqual(data.nextCheck(), day(2029, 11, 5))
        let plan = HealthReminders.plan(data, now: day(2027, 1, 2))
        XCTAssertEqual(plan.map { calendar.startOfDay(for: $0.fire) }, [day(2029, 10, 6), day(2029, 11, 5), day(2029, 12, 5)])
        XCTAssertTrue(plan[0].body.contains("2029"), "A check years away says its year")
        XCTAssertEqual(Set(plan.map { calendar.component(.hour, from: $0.fire) }), [9])
        XCTAssertEqual(HealthReminders.plan(data, now: day(2029, 11, 20)).count, 1, "Only the one still to come")
        // A day the doctor gave comes first, until a report from around then is here.
        data.plan.nextDate = day(2027, 2, 5)
        XCTAssertEqual(data.nextCheck(), day(2027, 2, 5))
        data.save(HealthReport(date: day(2027, 2, 1)))
        XCTAssertNil(data.plan.nextDate)
        XCTAssertEqual(data.nextCheck(), day(2030, 2, 1))
        data.plan.months = 0
        XCTAssertNil(data.nextCheck())
    }

    func testComparesWithTheReportBefore() {
        var data = HealthData()
        let old = HealthReport(date: day(2024, 11, 5), results: [HealthResult(test: "ldl", name: "LDL", value: 4.5, unit: "mmol/L", high: 3.4)])
        let new = HealthReport(date: day(2026, 11, 5), results: [HealthResult(test: "ldl", name: "LDL", value: 4.1, unit: "mmol/L", high: 3.4)])
        data.save(old); data.save(new)
        XCTAssertEqual(data.latest?.id, new.id)
        XCTAssertEqual(data.earlier(new.results[0], than: new)?.value, 4.5)
        XCTAssertNil(data.earlier(old.results[0], than: old))
        var other: HealthResult = new.results[0]
        other.unit = "mg/dL"
        XCTAssertNil(data.earlier(other, than: new), "Figures in two units aren't compared")
    }

    func testTheAIKeepsToTheResults() {
        var data = HealthData()
        let report = HealthReport(date: day(2026, 11, 5), place: "Contoh Clinic", results: HealthReader.read(self.report, now: day(2027, 1, 2)).results)
        data.save(report)
        let facts: String = HealthAI.facts(report, in: data)
        XCTAssertTrue(facts.contains("4.3"))
        XCTAssertFalse(facts.contains("Contoh"), "Neither the clinic nor the person is named")
        XCTAssertTrue(HealthAI.allowed("Your LDL is 4.3 mmol/L. Walk for 30 minutes, 5 days a week.", facts: facts))
        XCTAssertFalse(HealthAI.allowed("Your LDL is 5.3 mmol/L.", facts: facts), "A figure that isn't in the results")
        XCTAssertFalse(HealthAI.allowed("You have diabetes.", facts: facts))
        XCTAssertFalse(HealthAI.allowed("Your triglycerides are a bit high.", facts: facts), "They are in range")
        XCTAssertFalse(HealthAI.allowed("Take 20 mg every night.", facts: facts))
        XCTAssertNil(HealthAI.accepted(summary: "This may be cancer.", suggestions: [], facts: facts))
        XCTAssertEqual(HealthAI.accepted(summary: "Your sugar is a little high.", suggestions: ["Walk after dinner.", "Aim for 3.9."], facts: facts)?.suggestions, ["Walk after dinner."])
        // Rows it read itself must be printed on the lines it was given.
        let lines: [String] = ["Lipase activity serum 31 U/L normal 13 - 60"]
        XCTAssertEqual(HealthAI.grounded([["Lipase activity", "31", "U/L", "13 - 60"]], lines: lines).map(\.value), [31])
        XCTAssertTrue(HealthAI.grounded([["Lipase activity", "37", "U/L", "13 - 60"], ["Troponin", "31", "U/L", "13 - 60"]], lines: lines).isEmpty)
    }

    func testBackupsCarryBodyChecksAndNeverLoseOne() throws {
        let folder = "health-test-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(at: BodyHealthStore.url(folder)) }
        XCTAssertNil(try BodyHealthStore.read(folder))
        var kept = HealthData()
        kept.save(HealthReport(date: day(2026, 11, 5), place: "Here", results: [HealthResult(test: "ldl", name: "LDL", value: 4.1, unit: "mmol/L", high: 3.4)]))
        try BodyHealthStore.write(kept, folder)
        XCTAssertEqual(try BodyHealthStore.read(folder), kept)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder))
        defer { defaults.removePersistentDomain(forName: folder) }
        XCTAssertEqual(DeviceSettingsStore.capture(folder: folder, defaults: defaults)?.bodyHealth, kept)
        // A backup from before brings its report back beside the newer one.
        var backup = HealthData()
        backup.save(HealthReport(date: day(2024, 11, 5), place: "Before"))
        var settings = DeviceSettings()
        settings.bodyHealth = backup
        DeviceSettingsStore.apply(settings, folder: folder, defaults: defaults)
        XCTAssertEqual(try BodyHealthStore.read(folder)?.ordered.map(\.place), ["Here", "Before"])
        // The ledger that goes to cloud sync holds none of it.
        let ledger: String = String(decoding: try LocalStore.encode(Ledger()), as: UTF8.self)
        XCTAssertFalse(ledger.contains("bodyHealth"))
        // A file that can't be read is never taken for an empty one.
        try Data("broken".utf8).write(to: BodyHealthStore.url(folder))
        XCTAssertThrowsError(try BodyHealthStore.read(folder))
        DeviceSettingsStore.apply(settings, folder: folder, defaults: defaults)
        XCTAssertEqual(try Data(contentsOf: BodyHealthStore.url(folder)), Data("broken".utf8))
    }
}
