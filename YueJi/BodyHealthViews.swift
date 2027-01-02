import PhotosUI
import SwiftUI

// MARK: - Body health

/// Blood tests and body checks: the score, what is outside its range, what helps, and when to go again.
struct BodyHealthView: View {
    @Environment(\.locale) private var uiLocale
    @EnvironmentObject private var model: LedgerModel
    @ObservedObject private var store = BodyHealthStore.shared
    @State private var importing = false
    @State private var pickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var draft: HealthReportDraft?
    /// A report that waits for its password.
    @State private var locked: Data?
    @State private var askingPassword = false
    @State private var password = ""
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        let _ = uiLocale.identifier
        List {
            if reading {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(tr("正在读取报告…", "Reading your report…", "Membaca laporan anda…"))
                    }
                    .frame(minHeight: 44)
                }
            }
            if let report = store.data.latest {
                latest(report)
            } else if !reading {
                empty
            }
            HealthPlanSection()
            if !store.data.reports.isEmpty { history }
            Section {
                NavigationLink { TaxReliefView() } label: {
                    IslandRowLabel(title: tr("体检可以扣税", "Check-ups count for tax relief", "Pemeriksaan boleh tolak cukai"), symbol: "percent", color: IslandPalette.mint)
                }
            } footer: { notes }
        }
        .yuejiListSurface()
        .navigationTitle(tr("身体健康", "Body health", "Kesihatan badan"))
        .toolbar {
            if !store.data.reports.isEmpty {
                Menu { sources } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("添加报告", "Add a report", "Tambah laporan")).accessibilityIdentifier("bodyHealth.add").disabled(reading)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let issue): error = issue.localizedDescription
            }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) { _, items in if !items.isEmpty { open(items); photos = [] } }
        .sheet(item: $draft) { item in HealthReportEditor(draft: item).ledgerFeedback(modal: true) }
        .alert(tr("这份报告有密码", "This report has a password", "Laporan ini mempunyai kata laluan"), isPresented: $askingPassword) {
            SecureField(tr("密码", "Password", "Kata laluan"), text: $password)
            Button(tr("打开", "Open", "Buka")) { if let locked { unlock(locked) } }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) { locked = nil; password = "" }
        } message: {
            Text(tr("很多诊所用身份证号码。月记不会保存密码。", "Many clinics use your identity card number. YueJi doesn't keep the password.", "Banyak klinik menggunakan nombor kad pengenalan. YueJi tidak menyimpan kata laluan."))
        }
        .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        .onAppear { if !model.isPreview { store.load() } }
        .onDisappear { task?.cancel() }
    }

    // MARK: Parts of the page

    private var empty: some View {
        IslandEmptyState(title: tr("读懂你的体检报告", "Understand your health report", "Fahami laporan kesihatan anda"),
                         message: tr("选验血或体检的 PDF，月记会列出每项结果、给总分和建议。", "Choose the PDF of a blood test or body check. YueJi lists every result, gives a score and suggests what helps.", "Pilih PDF ujian darah atau pemeriksaan badan. YueJi menyenaraikan setiap keputusan, memberi skor dan cadangan."),
                         mood: .happy) {
            Button(tr("选择 PDF", "Choose PDF", "Pilih PDF")) { importing = true }.yuejiActionButton().accessibilityIdentifier("bodyHealth.choosePDF")
            // Borderless, or a tap anywhere in the row would press them all.
            HStack(spacing: 28) {
                Button(tr("用照片", "Use photos", "Guna foto")) { pickingPhotos = true }.frame(minHeight: 44)
                Button(tr("自己输入", "Type it in", "Taip sendiri")) { draft = HealthReportDraft() }.frame(minHeight: 44).accessibilityIdentifier("bodyHealth.type")
            }
            .buttonStyle(.borderless)
        }
        .listRowBackground(Color.clear)
    }
    @ViewBuilder private var sources: some View {
        Button { importing = true } label: { Label(tr("选择 PDF", "Choose PDF", "Pilih PDF"), systemImage: "doc.text") }
        Button { pickingPhotos = true } label: { Label(tr("用照片", "Use photos", "Guna foto"), systemImage: "photo") }
        Button { draft = HealthReportDraft() } label: { Label(tr("自己输入", "Type it in", "Taip sendiri"), systemImage: "keyboard") }
    }
    @ViewBuilder private func latest(_ report: HealthReport) -> some View {
        let score = HealthScore(report)
        Section { HealthScoreHeader(report: report, score: score) }.listSectionSpacing(8)
        if score.worst == .urgent {
            Section {
                Label(tr("有结果离正常范围很远。今天就联络医生，并带上报告。", "A result is far outside its range. Contact a doctor today and take the report with you.", "Satu keputusan jauh di luar julat. Hubungi doktor hari ini dan bawa laporan."),
                      systemImage: "exclamationmark.triangle.fill").labelStyle(.tight).foregroundStyle(IslandPalette.coral)
            }
        }
        HealthDoubtSection(report: report)
        if !score.outside.isEmpty {
            Section(titled: tr("范围以外", "Outside the range", "Di luar julat")) {
                ForEach(score.outside) { result in HealthResultLink(result: result, report: report) }
            }
        }
        HealthAdviceSections(report: report, score: score)
        if !score.parts.isEmpty {
            Section {
                ForEach(score.parts) { part in
                    NavigationLink { HealthReportView(id: report.id, area: part.area) } label: { HealthAreaRow(part: part) }
                }
            } header: {
                DashboardSectionHeader(title: tr("分数怎么来的", "What makes the score", "Asas skor"))
            } footer: {
                Text(tr("范围内 100 分，略偏 70，明显偏离 40，远离 10。先算各部分的平均，再算总平均。有一项明显偏离，总分最多 79；有一项远离，最多 39。这是月记的算法，不是医学标准。", "In range counts 100, a little outside 70, clearly outside 40 and far outside 10, averaged in each part and then across the parts. One clearly outside keeps the total at 79 or less, one far outside at 39 or less. This is YueJi's own score, not a medical one.", "Dalam julat dikira 100, sedikit di luar 70, jelas di luar 40 dan jauh di luar 10, dipuratakan bagi setiap bahagian dan kemudian semua bahagian. Satu yang jelas di luar mengehadkan jumlah kepada 79, satu yang jauh di luar kepada 39. Ini skor YueJi sendiri, bukan skor perubatan.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
    private var history: some View {
        Section(titled: tr("报告", "Reports", "Laporan")) {
            ForEach(store.data.ordered) { report in
                NavigationLink { HealthReportView(id: report.id) } label: { HealthReportRow(report: report) }
            }
        }
    }
    private var notes: some View {
        Text(tr("这不是诊断。看医生时带上报告，没问过医生不要自己开始或停药。报告只在这台 iPhone 上读取，不会同步到云端；备份里会有一份。", "This is not a diagnosis. Take the report to a doctor, and don't start or stop a medicine because of this page. Reports are read on this iPhone and never go to cloud sync; your backups hold a copy.", "Ini bukan diagnosis. Bawa laporan kepada doktor, dan jangan mula atau berhenti mengambil ubat kerana halaman ini. Laporan dibaca pada iPhone ini dan tidak disegerakkan ke awan; sandaran anda menyimpan satu salinan."))
            .foregroundStyle(IslandTheme.quiet)
    }

    // MARK: Reading

    private func open(_ url: URL) {
        let picture: Bool = url.pathExtension.lowercased() != "pdf"
        start {
            let access: Bool = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data: Data = try Data(contentsOf: url)
            if picture { return (data, try HealthReader.draft(photos: [data])) }
            return (data, nil)
        }
    }
    /// Reads the file's bytes, and then its results unless they come back already read.
    private func start(_ load: @escaping @Sendable () throws -> (Data, HealthReader.Draft?)) {
        begin {
            let worker = Task.detached(priority: .userInitiated) { () throws -> (Data, HealthReader.Draft?) in try load() }
            let (data, found): (Data, HealthReader.Draft?) = try await worker.value
            if let found { return found }
            return try await Self.pdf(data, password: nil) { locked = data }
        }
    }
    private static func pdf(_ data: Data, password: String?, whenLocked: () -> Void) async throws -> HealthReader.Draft {
        do {
            return try await Task.detached(priority: .userInitiated) { try HealthReader.draft(pdf: data, password: password) }.value
        } catch let failure as HealthReadFailure where failure == .locked {
            whenLocked()
            throw failure
        }
    }
    private func unlock(_ data: Data) {
        let entered: String = password.trimmingCharacters(in: .whitespaces)
        password = ""
        begin { try await Self.pdf(data, password: entered) {} }
    }
    private func open(_ items: [PhotosPickerItem]) {
        begin {
            var pictures: [Data] = []
            for item in items {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw HealthReadFailure.unreadable }
                pictures.append(data)
            }
            let all: [Data] = pictures
            return try await Task.detached(priority: .userInitiated) { try HealthReader.draft(photos: all) }.value
        }
    }
    private func begin(_ read: @escaping @MainActor () async throws -> HealthReader.Draft) {
        task?.cancel()
        reading = true
        task = Task {
            defer { reading = false }
            do {
                var found: HealthReader.Draft = try await read()
                if !found.unread.isEmpty, YueJiAI.appleModelReady { await ask(&found) }
                try Task.checkCancellation()
                guard !found.results.isEmpty else { throw HealthReadFailure.nothingFound }
                locked = nil
                draft = HealthReportDraft(found)
            } catch is CancellationError {
            } catch let failure as HealthReadFailure where failure == .locked {
                askingPassword = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
    /// The iPhone's AI reads the lines the rules left. What it finds must be printed on them.
    private func ask(_ found: inout HealthReader.Draft) async {
        let lines: [String] = Array(found.unread.prefix(60))
        for start in stride(from: 0, to: lines.count, by: 20) {
            guard !Task.isCancelled else { return }
            let part: [String] = Array(lines[start..<min(start + 20, lines.count)]).map { String($0.prefix(140)) }
            guard let rows = try? await YueJiAI.healthRows(part) else { return }
            for result in HealthAI.grounded(rows, lines: part) {
                let twice: Bool = found.results.contains { $0.test.isEmpty ? $0.name.lowercased() == result.name.lowercased() : $0.test == result.test }
                if !twice { found.results.append(result) }
            }
        }
    }
}

/// The score, in the same ring as Money health, with what it stands on.
private struct HealthScoreHeader: View {
    let report: HealthReport
    let score: HealthScore
    var body: some View {
        let outside: Int = score.outside.count
        let judged: Int = score.judged
        let unsure: Int = report.results.filter { $0.doubt == true }.count
        HStack(spacing: 18) {
            MoneyHealthRing(score: score.score, ready: judged, total: max(judged, HealthScore.minimum), label: tr("身体健康分数", "Body health score", "Skor kesihatan badan"))
            VStack(alignment: .leading, spacing: 4) {
                Text(score.score.map(HealthScore.grade) ?? tr("还不能评分", "Not enough to score", "Belum cukup untuk dinilai")).font(.title2.bold())
                Text(outside == 0 ? tr("\(judged) 项结果都在范围内", LocalizedPhrase("All \(judged) results in range"), "Semua \(judged) keputusan dalam julat")
                    : tr("\(judged) 项结果中有 \(outside) 项在范围外", LocalizedPhrase("\(outside) of \(judged) results outside the range"), "\(outside) daripada \(judged) keputusan di luar julat"))
                    .font(.subheadline)
                if unsure > 0 {
                    Text(tr("\(unsure) 项等你核对，还没计分", LocalizedPhrase("\(unsure) to check, not counted yet"), "\(unsure) perlu disemak, belum dikira"))
                        .font(.subheadline).foregroundStyle(IslandPalette.pumpkin)
                }
                Text([healthDay(report.date), report.place].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
        }
        .pageRow(top: 12, bottom: 12)
    }
}

/// What to do: in the AI's words where the iPhone has one, and always the built-in advice for what is outside.
private struct HealthAdviceSections: View {
    @EnvironmentObject private var model: LedgerModel
    let report: HealthReport
    let score: HealthScore
    @State private var writing = false
    private var written: Bool { report.summary != nil && report.language == AppLanguage.code }
    private var key: String { report.id + "|" + AppLanguage.code + "|" + (written ? "done" : "") }
    var body: some View {
        let advice: [HealthAdvice] = HealthAdvice.list(score)
        if writing || written {
            Section {
                if let summary = report.summary, written {
                    Text(summary).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array((report.suggestions ?? []).enumerated()), id: \.offset) { _, line in
                        Label(line, systemImage: "checkmark.circle").labelStyle(.tight).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(tr("AI 正在看你的结果…", "The AI is looking at your results…", "AI sedang melihat keputusan anda…")).foregroundStyle(IslandTheme.quiet)
                    }
                }
            } header: {
                DashboardSectionHeader(title: tr("AI 分析", "AI analysis", "Analisis AI"))
            } footer: {
                Text(tr("由 iPhone 上的 Apple AI 写成，没有上传。可能出错，以医生的话为准。", "Written by Apple's AI on your iPhone; nothing was uploaded. It can be wrong: what your doctor says comes first.", "Ditulis oleh AI Apple pada iPhone anda; tiada apa dimuat naik. Ia boleh silap: utamakan nasihat doktor.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        Section {
            if advice.isEmpty {
                HealthAdviceRow(symbol: "checkmark.seal.fill", color: IslandPalette.mint, title: tr("保持下去", "Keep going", "Teruskan"),
                                text: tr("每周快走 150 分钟，多吃蔬菜，少糖少盐，睡 7 到 8 小时。", "Walk briskly for 150 minutes a week, eat plenty of vegetables, go easy on sugar and salt, and sleep 7 to 8 hours.", "Berjalan pantas 150 minit seminggu, makan banyak sayur, kurangkan gula dan garam, serta tidur 7 hingga 8 jam."))
            }
            ForEach(advice) { item in HealthAdviceRow(symbol: symbol(item.topic), color: item.level.color, title: item.title, text: item.text) }
            if score.worst == .clear {
                HealthAdviceRow(symbol: "stethoscope", color: IslandPalette.coral, title: tr("带报告去看医生", "Take the report to a doctor", "Bawa laporan kepada doktor"),
                                text: tr("有结果明显在范围外。最近约个时间，请医生看看要不要复查。", "Something is clearly outside its range. Book a visit soon and ask whether to test again.", "Ada keputusan yang jelas di luar julat. Tempah lawatan tidak lama lagi dan tanya sama ada perlu diuji semula."))
            }
        } header: {
            DashboardSectionHeader(title: tr("建议", "What helps", "Apa yang membantu"))
        } footer: {
            if !YueJiAI.appleModelReady, !written {
                Text(tr("这些建议来自月记内置的资料。开启 Apple Intelligence 后，这里会多一段 AI 分析。", "These come from YueJi's built-in guide. With Apple Intelligence turned on, an AI analysis appears here too.", "Cadangan ini daripada panduan terbina YueJi. Dengan Apple Intelligence dihidupkan, analisis AI juga muncul di sini.")).foregroundStyle(IslandTheme.quiet)
            }
        }
        .task(id: key) { await write() }
    }
    private func symbol(_ topic: HealthTopic) -> String {
        BodyTest.all.first { $0.topic == topic }?.area.symbol ?? HealthArea.other.symbol
    }
    private func write() async {
        // With nothing outside there is nothing to explain, and a model asked anyway looks for a fault.
        guard !written, !model.isPreview, YueJiAI.appleModelReady, score.judged >= HealthScore.minimum, !score.outside.isEmpty,
              !report.results.contains(where: { $0.doubt == true }) else { return }
        writing = true
        defer { writing = false }
        let language: String = AppLanguage.code
        let facts: String = HealthAI.facts(report, in: BodyHealthStore.shared.data)
        guard let answer = try? await YueJiAI.bodyHealth(facts: facts), !Task.isCancelled, language == AppLanguage.code else { return }
        let read: [HealthResult] = report.results
        try? BodyHealthStore.shared.change { data in
            // Only for the results it was written about.
            guard let index = data.reports.firstIndex(where: { $0.id == report.id }), data.reports[index].results == read else { return }
            data.reports[index].summary = answer.summary
            data.reports[index].suggestions = answer.suggestions
            data.reports[index].language = language
        }
    }
}

private struct HealthAdviceRow: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String
    var body: some View {
        RecordRow(symbol: symbol, color: color, title: title) { EmptyView() } details: {
            Text(text).font(.subheadline).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HealthAreaRow: View {
    let part: HealthScore.Part
    /// One result alone reads as itself, not "All 1".
    private var words: String {
        let outside: Int = part.outside
        let judged: Int = part.judged
        if judged == 1, outside == 0 { return tr("在范围内", "In range", "Dalam julat") }
        if judged == 1 { return tr("在范围外", "Outside the range", "Di luar julat") }
        if outside == 0 { return tr("\(judged) 项都在范围内", LocalizedPhrase("All \(judged) in range"), "Semua \(judged) dalam julat") }
        return tr("\(judged) 项中 \(outside) 项在范围外", LocalizedPhrase("\(outside) of \(judged) outside"), "\(outside) daripada \(judged) di luar")
    }
    var body: some View {
        RecordRow(symbol: part.area.symbol, color: moneyHealthColor(part.score), title: part.area.title) {
            Text(String(part.score)).foregroundStyle(moneyHealthColor(part.score))
        } details: {
            ThinMeter(value: Double(part.score) / 100, tint: moneyHealthColor(part.score)).padding(.vertical, 2)
            Text(words).font(.footnote).foregroundStyle(IslandTheme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HealthReportRow: View {
    let report: HealthReport
    var body: some View {
        let score = HealthScore(report)
        let count: Int = report.results.count
        RecordRow(symbol: "doc.text.fill", color: IslandPalette.sky, title: healthDay(report.date)) {
            if let total = score.score { Text(String(total)).foregroundStyle(moneyHealthColor(total)) }
        } details: {
            Text([report.place, tr("\(count) 项结果", LocalizedPhrase("\(count) results"), "\(count) keputusan")].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(IslandTheme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - One result

/// Where a value stands: the green stretch is its range, the dot is the value.
private struct HealthRangeBar: View {
    let result: HealthResult
    private var scale: (from: Double, to: Double) {
        let value: Double = result.value
        if let low = result.low, let high = result.high {
            let room: Double = max((high - low) * 0.6, 0.001)
            return (min(low - room, value - room * 0.2), max(high + room, value + room * 0.2))
        }
        if let high = result.high { return (0, max(high * 1.6, value * 1.1, 0.001)) }
        if let low = result.low { return (0, max(low * 2, value * 1.1, 0.001)) }
        return (0, 1)
    }
    var body: some View {
        let ends: (from: Double, to: Double) = scale
        let width: Double = max(ends.to - ends.from, 0.001)
        let start: Double = ((result.low ?? ends.from) - ends.from) / width
        let stop: Double = ((result.high ?? ends.to) - ends.from) / width
        let dot: Double = min(max((result.value - ends.from) / width, 0), 1)
        GeometryReader { proxy in
            let full: CGFloat = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18)).frame(height: 6)
                Capsule().fill(IslandPalette.mint.opacity(0.55)).frame(width: max(full * CGFloat(stop - start), 6), height: 6).offset(x: full * CGFloat(start))
                Circle().fill(result.level?.color ?? IslandTheme.quiet)
                    .overlay(Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2))
                    .frame(width: 14, height: 14).offset(x: (full - 14) * CGFloat(dot))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 16)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A result as a row: its name and value, where it stands, and in words how that is.
private struct HealthResultRow: View {
    let result: HealthResult
    var before: (value: Double, date: Date)? = nil
    private var verdict: String {
        if result.doubt == true { return tr("请对照报告，还没计分", "Check it on your report; not counted yet", "Semak pada laporan; belum dikira") }
        if result.mark == "normal" { return tr("你的报告说正常", "Normal on your report", "Normal pada laporan anda") }
        guard let level = result.level else { return tr("没有范围，不计分", "No range, so not scored", "Tiada julat, jadi tidak dinilai") }
        let words: String = level.words(above: (result.side ?? 1) > 0)
        return result.rangeText.isEmpty ? words : words + " · " + tr("范围", "range", "julat") + " " + result.rangeText
    }
    var body: some View {
        let level: HealthLevel? = result.level
        RecordRow(symbol: result.known?.area.symbol ?? HealthArea.other.symbol, color: level?.color ?? IslandPalette.pebble, title: result.title) {
            (Text(result.figure) + Text(result.unit.isEmpty ? "" : " " + result.unit).font(.footnote).foregroundStyle(IslandTheme.quiet))
        } details: {
            if result.low != nil || result.high != nil, result.doubt != true, result.mark != "normal" { HealthRangeBar(result: result) }
            Text(verdict).font(.footnote).foregroundStyle(level == nil || level == .inRange ? IslandTheme.quiet : level?.color ?? IslandTheme.quiet)
            if let before {
                let earlier: String = HealthResult.figure(before.value)
                let day: String = healthDay(before.date)
                Text(tr("\(day) 是 \(earlier)", LocalizedPhrase("\(earlier) on \(day)"), "\(earlier) pada \(day)")).font(.footnote).foregroundStyle(IslandTheme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HealthResultLink: View {
    @ObservedObject private var store = BodyHealthStore.shared
    let result: HealthResult
    let report: HealthReport
    var body: some View {
        NavigationLink { HealthResultView(result: result, report: report) } label: {
            HealthResultRow(result: result, before: store.data.earlier(result, than: report))
        }
    }
}

/// A result to compare with the paper: what was printed, what was read from it, and what the report says about it.
private struct HealthCheckRow: View {
    let result: HealthResult
    let settle: (HealthResult) -> Void
    let fix: () -> Void
    private var read: String {
        let value: String = result.figure + (result.unit.isEmpty ? "" : " " + result.unit)
        let range: String = result.rangeText
        if range.isEmpty { return tr("读到 \(value)，没有范围", LocalizedPhrase("Read as \(value), with no range"), "Dibaca sebagai \(value), tanpa julat") }
        if result.usual == true { return tr("读到 \(value)；报告的范围看不清，一般是 \(range)", LocalizedPhrase("Read as \(value). The range wasn't clear; the usual one is \(range)"), "Dibaca sebagai \(value). Julat tidak jelas; biasanya \(range)") }
        return tr("读到 \(value)，范围 \(range)", LocalizedPhrase("Read as \(value), range \(range)"), "Dibaca sebagai \(value), julat \(range)")
    }
    private func choose(_ mark: String?) {
        var settled: HealthResult = result
        settled.doubt = nil
        if let mark { settled.mark = mark }
        FeedbackHaptics.selection()
        settle(settled)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RecordRow(symbol: result.known?.area.symbol ?? HealthArea.other.symbol, color: IslandPalette.pumpkin, title: result.title) { EmptyView() } details: {
                Text(read).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                if let line = result.line, !line.isEmpty {
                    Text(tr("报告上写：", "Printed: ", "Dicetak: ") + line).font(.footnote).foregroundStyle(IslandTheme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
        .padding(.bottom, 6)
    }
    // Each has its own style, or a tap anywhere in the row would press them all.
    @ViewBuilder private var buttons: some View {
        Button(tr("报告说正常", "It's normal", "Ia normal")) { choose("normal") }.yuejiActionButton(color: IslandPalette.mint).accessibilityIdentifier("bodyHealth.normal")
        if result.isOutside {
            Button((result.reading ?? 1) > 0 ? tr("真的偏高", "It's high", "Ia tinggi") : tr("真的偏低", "It's low", "Ia rendah")) { choose(nil) }
                .yuejiActionButton(color: IslandPalette.pumpkin).accessibilityIdentifier("bodyHealth.outside")
        }
        Button(tr("改数字", "Fix figures", "Betulkan")) { fix() }.yuejiActionButton(color: IslandPalette.pebble)
    }
}

/// What is still to be compared with the paper in a report that is kept.
private struct HealthDoubtSection: View {
    @ObservedObject private var store = BodyHealthStore.shared
    let report: HealthReport
    @State private var editing: HealthResult?
    @State private var error: String?
    var body: some View {
        let open: [HealthResult] = report.results.filter { $0.doubt == true }
        if !open.isEmpty {
            Section {
                ForEach(open) { result in HealthCheckRow(result: result) { change($0) } fix: { editing = result } }
            } header: {
                // Here and not on the section, which would hand them to every row of it.
                DashboardSectionHeader(title: tr("请对照报告", "Check these on your report", "Semak ini pada laporan"))
                    .sheet(item: $editing) { result in HealthResultEditor(original: result, isNew: false) { change($0) } remove: { remove(result.id) } }
                    .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
            } footer: {
                Text(tr("这几项看起来在范围外，但可能是读错了。核对后才会计分。", "These looked outside their range, but may have been misread. They count once you have checked them.", "Ini nampak di luar julat, tetapi mungkin tersalah baca. Ia dikira selepas anda semak.")).foregroundStyle(IslandTheme.quiet)
            }
        }
    }
    private func update(_ action: (inout HealthReport) -> Void) {
        do {
            try store.change { data in
                guard let index = data.reports.firstIndex(where: { $0.id == report.id }) else { return }
                action(&data.reports[index])
                // Another set of results needs another analysis.
                data.reports[index].summary = nil; data.reports[index].suggestions = nil; data.reports[index].language = nil
            }
        } catch { self.error = error.localizedDescription }
    }
    private func change(_ result: HealthResult) {
        update { report in
            if let index = report.results.firstIndex(where: { $0.id == result.id }) { report.results[index] = result }
        }
    }
    private func remove(_ id: String) { update { $0.results.removeAll { $0.id == id } } }
}

/// One result on its own: what helps, where its range comes from, and the same test in every report.
struct HealthResultView: View {
    @Environment(\.locale) private var uiLocale
    @ObservedObject private var store = BodyHealthStore.shared
    let result: HealthResult
    let report: HealthReport
    /// As it is kept now: it may have been checked on this page.
    private var now: HealthResult { store.data.reports.first { $0.id == report.id }?.results.first { $0.id == result.id } ?? result }
    private var past: [(date: Date, result: HealthResult)] {
        store.data.ordered.compactMap { item in
            let match: HealthResult? = item.results.first { result.test.isEmpty ? $0.name.lowercased() == result.name.lowercased() : $0.test == result.test }
            return match.map { (item.date, $0) }
        }
    }
    var body: some View {
        let _ = uiLocale.identifier
        List {
            Section { HealthResultRow(result: now) } footer: {
                if now.usual == true {
                    Text(tr("报告没有印范围，这里用的是成年人一般的范围。", "The report printed no range, so this is the usual one for adults.", "Laporan tidak mencetak julat, jadi ini julat biasa bagi orang dewasa.")).foregroundStyle(IslandTheme.quiet)
                }
            }
            if now.doubt == true {
                HealthDoubtSection(report: HealthReport(id: report.id, date: report.date, results: [now]))
            }
            if let side = now.side, side != 0 {
                let words: (title: String, text: String) = HealthAdvice.advice(result.known?.topic ?? .other, above: side > 0)
                Section(titled: tr("建议", "What helps", "Apa yang membantu")) {
                    HealthAdviceRow(symbol: result.known?.area.symbol ?? HealthArea.other.symbol, color: now.level?.color ?? IslandPalette.pebble, title: words.title, text: words.text)
                }
            }
            if past.count > 1 {
                Section(titled: tr("每次的结果", "Each time", "Setiap kali")) {
                    ForEach(Array(past.enumerated()), id: \.offset) { _, item in
                        LabeledContent(healthDay(item.date)) {
                            Text(item.result.figure + (item.result.unit.isEmpty ? "" : " " + item.result.unit)).monospacedDigit()
                                .foregroundStyle(item.result.level == nil || item.result.level == .inRange ? Color.primary : item.result.level?.color ?? Color.primary)
                        }
                    }
                }
            }
        }
        .yuejiListSurface().navigationTitle(result.title).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - One report

/// Every result of a report by part of the body, or of one part only.
struct HealthReportView: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = BodyHealthStore.shared
    let id: String
    var area: HealthArea? = nil
    @State private var editing: HealthReportDraft?
    @State private var confirmingDelete = false
    @State private var error: String?
    var body: some View {
        let _ = uiLocale.identifier
        List {
            if let report = store.data.reports.first(where: { $0.id == id }) {
                if area == nil {
                    Section { HealthScoreHeader(report: report, score: HealthScore(report)) }.listSectionSpacing(8)
                    HealthDoubtSection(report: report)
                }
                ForEach(HealthArea.allCases.filter { area == nil || $0 == area }) { part in
                    let results: [HealthResult] = report.results.filter { ($0.known?.area ?? .other) == part }
                    if !results.isEmpty {
                        Section {
                            ForEach(results) { result in HealthResultLink(result: result, report: report) }
                        } header: {
                            if area == nil { DashboardSectionHeader(title: part.title) }
                        }
                    }
                }
                if area == nil {
                    Section {
                        Button(tr("删除这份报告", "Delete this report", "Padam laporan ini"), role: .destructive) { confirmingDelete = true }
                            .confirmationDialog(tr("删除这份报告？", "Delete this report?", "Padam laporan ini?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button(tr("删除", "Delete", "Padam"), role: .destructive) { delete() }
                            }
                    }
                }
            }
        }
        .yuejiListSurface()
        .navigationTitle(area?.title ?? tr("报告", "Report", "Laporan")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if area == nil, let report = store.data.reports.first(where: { $0.id == id }) {
                Button(tr("编辑", "Edit", "Edit")) { editing = HealthReportDraft(report) }
            }
        }
        .sheet(item: $editing) { item in HealthReportEditor(draft: item).ledgerFeedback(modal: true) }
        .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func delete() {
        do { try store.change { data in data.reports.removeAll { $0.id == id } }; dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// A report before it is saved.
struct HealthReportDraft: Identifiable {
    let id = UUID()
    var report: HealthReport
    var isNew = true
    /// Read from a file, rather than typed.
    var read = false
    /// Lines with a figure that couldn't be placed.
    var missed = 0
    init() { report = HealthReport(date: Calendar.app.startOfDay(for: Date())) }
    init(_ report: HealthReport) { self.report = report; isNew = false }
    init(_ found: HealthReader.Draft) {
        // What looks outside its range counts only once it has been compared with the paper, unless the lab marked it itself.
        let results: [HealthResult] = found.results.map { item in
            var result: HealthResult = item
            if result.isOutside, result.byFigures == 0 || result.mark == nil { result.doubt = true }
            return result
        }
        report = HealthReport(date: found.date ?? Calendar.app.startOfDay(for: Date()), place: found.place, results: results)
        read = true
        missed = found.unread.count
    }
}

/// What was read, to be checked against the paper before it is kept. Every line can be corrected, added or taken out.
struct HealthReportEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: LedgerModel
    @State private var draft: HealthReportDraft
    @State private var editing: HealthResult?
    @State private var error: String?
    init(draft: HealthReportDraft) { _draft = State(initialValue: draft) }
    var body: some View {
        let _ = uiLocale.identifier
        let count: Int = draft.report.results.count
        let unsure: [HealthResult] = draft.report.results.filter { $0.doubt == true }
        NavigationStack {
            Form {
                if !unsure.isEmpty {
                    Section {
                        ForEach(unsure) { result in HealthCheckRow(result: result) { put($0) } fix: { editing = result } }
                    } header: {
                        DashboardSectionHeader(title: tr("先核对这 \(unsure.count) 项", LocalizedPhrase("Check these \(unsure.count) first"), "Semak \(unsure.count) ini dahulu"))
                    } footer: {
                        Text(tr("它们看起来在范围外，但可能是读错了。看一看报告再选。没核对的不会计分。", "They look outside their range, but may have been misread. Look at your report, then choose. What you leave isn't counted.", "Ini nampak di luar julat, tetapi mungkin tersalah baca. Lihat laporan, kemudian pilih. Yang dibiarkan tidak dikira.")).foregroundStyle(IslandTheme.quiet)
                    }
                }
                Section {
                    DatePicker(tr("检查日期", "Test date", "Tarikh ujian"), selection: $draft.report.date, in: ...Date(), displayedComponents: .date)
                    TextField(tr("诊所或化验所（可选）", "Clinic or lab (optional)", "Klinik atau makmal (pilihan)"), text: $draft.report.place)
                }
                Section {
                    ForEach(draft.report.results.filter { $0.doubt != true }) { result in
                        Button { editing = result } label: {
                            HStack(spacing: 12) { HealthResultRow(result: result); RowChevron() }.rowInk()
                        }
                    }
                    Button { editing = HealthResult(name: "", value: 0) } label: { Label(tr("加一项结果", "Add a result", "Tambah keputusan"), systemImage: "plus") }
                        .accessibilityIdentifier("bodyHealth.addResult")
                } header: {
                    if count > 0 { DashboardSectionHeader(title: tr("\(count) 项结果", LocalizedPhrase("\(count) results"), "\(count) keputusan")) }
                } footer: {
                    if draft.read {
                        Text(tr("请对照报告检查数字，点一下就能改。只读取有数字的结果。", "Check the figures against your report; tap one to correct it. Only results with a figure are read.", "Semak angka dengan laporan anda; ketik untuk membetulkan. Hanya keputusan berangka dibaca.")
                            + (draft.missed > 0 ? " " + tr("有些行看不清，可能要自己加。", "Some lines weren't clear, so a result may be missing.", "Sesetengah baris tidak jelas, jadi mungkin ada keputusan yang tertinggal.") : ""))
                            .foregroundStyle(IslandTheme.quiet)
                    }
                }
            }
            .yuejiListSurface().yuejiSheetSurface()
            .navigationTitle(draft.read ? tr("检查结果", "Check the results", "Semak keputusan") : draft.isNew ? tr("新报告", "New report", "Laporan baharu") : tr("编辑报告", "Edit report", "Edit laporan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { save() }.yuejiPrimaryButton().disabled(count == 0) }
            }
            .sheet(item: $editing) { result in
                HealthResultEditor(original: result, isNew: !draft.report.results.contains { $0.id == result.id }) { saved in put(saved) } remove: { draft.report.results.removeAll { $0.id == result.id } }
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func put(_ result: HealthResult) {
        withAnimation(YueJiMotion.press) {
            if let index = draft.report.results.firstIndex(where: { $0.id == result.id }) { draft.report.results[index] = result } else { draft.report.results.append(result) }
        }
    }
    private func save() {
        var report: HealthReport = draft.report
        report.place = report.place.trimmingCharacters(in: .whitespacesAndNewlines)
        // Another set of results needs another analysis.
        report.summary = nil; report.suggestions = nil; report.language = nil
        let first: Bool = BodyHealthStore.shared.data.reports.isEmpty
        do {
            try BodyHealthStore.shared.change { $0.save(report) }
            if first { Task { await RenewalReminders.requestPermissionIfNeeded(); await HealthReminders.sync() } }
            model.showSaved()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct HealthResultEditor: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dismiss) private var dismiss
    let original: HealthResult
    let isNew: Bool
    let save: (HealthResult) -> Void
    let remove: () -> Void
    @State private var test = ""
    @State private var name = ""
    @State private var value = ""
    @State private var unit = ""
    @State private var low = ""
    @State private var high = ""
    @State private var normal = false
    @State private var initialized = false
    @State private var error: String?
    private static let units: [String] = ["", "mmol/L", "µmol/L", "nmol/L", "pmol/L", "mmol/mol", "%", "g/L", "g/dL", "mg/L", "mg/dL", "µg/L", "µg/dL", "ng/mL", "pg/mL", "ng/dL", "pg", "fL", "×10⁹/L", "×10¹²/L",
                                          "U/L", "U/mL", "mIU/L", "µIU/mL", "mU/L", "mEq/L", "mL/min", "mm/hr", "mmHg", "bpm", "kg/m²", "cm"]
    private func number(_ title: String, _ text: Binding<String>) -> some View {
        NamedField(name: title) { TextField("0", text: text).keyboardType(.decimalPad).monospacedDigit() }
    }
    var body: some View {
        let _ = uiLocale.identifier
        NavigationStack {
            Form {
                Section {
                    Picker(tr("检查", "Test", "Ujian"), selection: $test) {
                        Text(tr("其他", "Another test", "Ujian lain")).tag("")
                        ForEach(HealthArea.allCases.filter { area in BodyTest.all.contains { $0.area == area } }) { area in
                            Section(area.title) { ForEach(BodyTest.all.filter { $0.area == area }) { Text($0.name()).tag($0.id) } }
                        }
                    }
                    .pickerStyle(.navigationLink)
                    if test.isEmpty { TextField(tr("报告上的名称", "Name on the report", "Nama pada laporan"), text: $name) }
                    number(tr("结果", "Result", "Keputusan"), $value)
                    Picker(tr("单位", "Unit", "Unit"), selection: $unit) {
                        ForEach(Self.units.contains(unit) ? Self.units : Self.units + [unit], id: \.self) { Text($0.isEmpty ? tr("无", "None", "Tiada") : $0).tag($0) }
                    }
                }
                Section {
                    number(tr("最低", "From", "Dari"), $low)
                    number(tr("最高", "Up to", "Hingga"), $high)
                    Toggle(tr("报告说这项正常", "My report says it's normal", "Laporan saya kata normal"), isOn: $normal)
                } header: {
                    DashboardSectionHeader(title: tr("报告上的范围", "Range on the report", "Julat pada laporan"))
                } footer: {
                    Text(tr("只有一边就填一边。两边都空，就用成年人一般的范围（如果有）。", "Fill in one side if only one is printed. With both empty, the usual range for adults is used where there is one.", "Isi satu sahaja jika hanya satu dicetak. Jika kedua-duanya kosong, julat biasa orang dewasa digunakan jika ada.")).foregroundStyle(IslandTheme.quiet)
                }
                if !isNew {
                    Section { Button(tr("删除这一项", "Remove this result", "Buang keputusan ini"), role: .destructive) { remove(); dismiss() } }
                }
            }
            .yuejiListSurface().numberPadBar().yuejiSheetSurface()
            .navigationTitle(isNew ? tr("加一项结果", "Add a result", "Tambah keputusan") : original.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("确认保存", "Confirm", "Sahkan"), systemImage: "checkmark") { finish() }.yuejiPrimaryButton() }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                test = original.test; name = original.name; unit = original.unit; normal = original.mark == "normal"
                if !isNew { value = original.figure }
                // The usual range isn't the report's, so it isn't shown as if it were.
                guard original.usual != true else { return }
                low = original.low.map(HealthResult.figure) ?? ""; high = original.high.map(HealthResult.figure) ?? ""
            }
            .onChange(of: test) { _, id in
                // Typed in by hand: the unit most labs here use, there to be changed.
                guard initialized, isNew, let known = BodyTest.find(id) else { return }
                unit = known.base
            }
            .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
    private func figure(_ text: String) throws -> Double? {
        let clean: String = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !clean.isEmpty else { return nil }
        guard let value = Double(clean), value.isFinite, value >= 0, value <= 1_000_000 else {
            throw reviewError("请填数字，例如 5.4。", "Enter a figure, for example 5.4.", "Masukkan angka, contohnya 5.4.")
        }
        return value
    }
    private func finish() {
        do {
            guard let amount = try figure(value) else { throw reviewError("请填结果的数字。", "Enter the result's figure.", "Masukkan angka keputusan.") }
            let label: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let known: BodyTest? = BodyTest.find(test)
            guard known != nil || !label.isEmpty else { throw reviewError("请选检查，或填名称。", "Choose a test or enter its name.", "Pilih ujian atau masukkan namanya.") }
            let from: Double? = try figure(low), to: Double? = try figure(high)
            if let from, let to, from >= to { throw reviewError("最低要小过最高。", "The range must go from the lower figure to the higher.", "Julat mesti daripada angka rendah kepada tinggi.") }
            var result: HealthResult = original
            let same: Bool = from == original.low && to == original.high && original.usual != true
            result.test = known?.id ?? ""
            result.name = known == nil ? String(label.prefix(200)) : (original.name.isEmpty ? known?.name() ?? "" : original.name)
            result.value = amount; result.unit = unit
            result.low = from; result.high = to
            if !same { result.open = nil }
            // The printed mark belonged to the figure as it was read.
            if amount != original.value || !same { result.mark = nil }
            // Typed or looked at by the person, so there is no doubt left.
            result.doubt = nil
            if normal { result.mark = "normal" } else if result.mark == "normal" { result.mark = nil }
            result.usual = nil
            if result.mark == nil { result.fillUsualRange() }
            save(result)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - The next check

/// How often to go, and the day that makes.
private struct HealthPlanSection: View {
    @ObservedObject private var store = BodyHealthStore.shared
    @State private var error: String?
    /// The choices that aren't a number of months.
    private static let never = 0
    private static let chosen = -1
    private var selection: Int { store.data.plan.nextDate != nil ? Self.chosen : store.data.plan.months }
    private static func label(_ months: Int) -> String {
        switch months {
        case never: return tr("不提醒", "No reminder", "Tiada peringatan")
        case chosen: return tr("医生给的日期", "A day my doctor gave", "Tarikh daripada doktor")
        case 6: return tr("每 6 个月", "Every 6 months", "Setiap 6 bulan")
        case 12: return tr("每年", "Every year", "Setiap tahun")
        default:
            let years: Int = months / 12
            return tr("每 \(years) 年", LocalizedPhrase("Every \(years) years"), "Setiap \(years) tahun")
        }
    }
    var body: some View {
        let due: Date? = store.data.nextCheck()
        Section {
            Picker(tr("多久检查一次", "How often", "Berapa kerap"), selection: Binding(get: { selection }, set: { choose($0) })) {
                ForEach(HealthPlan.choices, id: \.self) { Text(Self.label($0)).tag($0) }
                Text(Self.label(Self.chosen)).tag(Self.chosen)
                Text(Self.label(Self.never)).tag(Self.never)
            }
            .accessibilityIdentifier("bodyHealth.often")
            if let day = store.data.plan.nextDate {
                DatePicker(tr("下次体检", "Next check", "Pemeriksaan seterusnya"), selection: Binding(get: { day }, set: { value in change { $0.plan.nextDate = value } }), displayedComponents: .date)
            } else if store.data.plan.months > 0 {
                if store.data.reports.isEmpty {
                    if let last = store.data.plan.lastCheck {
                        DatePicker(tr("上次体检", "Last check", "Pemeriksaan terakhir"), selection: Binding(get: { last }, set: { value in change { $0.plan.lastCheck = value } }), in: ...Date(), displayedComponents: .date)
                    } else {
                        Button(tr("填上次体检的日期", "Set the date of your last check", "Tetapkan tarikh pemeriksaan terakhir")) {
                            change { $0.plan.lastCheck = Calendar.app.startOfDay(for: Date()) }
                            Task { await RenewalReminders.requestPermissionIfNeeded(); await HealthReminders.sync() }
                        }
                        .accessibilityIdentifier("bodyHealth.lastCheck")
                    }
                }
                if let due {
                    LabeledContent(tr("下次体检", "Next check", "Pemeriksaan seterusnya")) {
                        Text(due < Date() ? tr("该去了", "Due now", "Sudah tiba") : healthDay(due)).foregroundStyle(due < Date() ? IslandPalette.pumpkin : IslandTheme.quiet)
                    }
                }
            }
        } header: {
            DashboardSectionHeader(title: tr("提醒去体检", "Body check reminder", "Peringatan pemeriksaan badan"))
        } footer: {
            Text(tr("到期前一个月和当天会提醒你。年轻又健康，可以每 2 到 3 年一次；40 岁以上，或有结果在范围外，最好每年一次。以医生的建议为准。", "You are reminded a month before and on the day. Every 2 to 3 years suits most young, healthy adults; from 40, or with a result outside its range, once a year is better. Your doctor's advice comes first.", "Anda diingatkan sebulan sebelum dan pada harinya. Setiap 2 hingga 3 tahun sesuai bagi kebanyakan orang muda yang sihat; dari umur 40, atau jika ada keputusan di luar julat, sekali setahun lebih baik. Utamakan nasihat doktor.")).foregroundStyle(IslandTheme.quiet)
        }
        .alert(tr("请检查", "Please check", "Sila semak"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }
    private func choose(_ value: Int) {
        change { data in
            if value == Self.chosen {
                data.plan.nextDate = Calendar.app.date(byAdding: .month, value: 3, to: Calendar.app.startOfDay(for: Date()))
            } else {
                data.plan.nextDate = nil
                data.plan.months = value
            }
        }
        if value != Self.never { Task { await RenewalReminders.requestPermissionIfNeeded(); await HealthReminders.sync() } }
    }
    private func change(_ action: (inout HealthData) -> Void) {
        do { try store.change(action) } catch { self.error = error.localizedDescription }
    }
}
