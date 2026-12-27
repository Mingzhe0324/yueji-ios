import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct StatementBatch: Identifiable {
    let id: String
    let date: Date
    let notices: [TNGNotice]
}

/// PDF parsing is local. The selected AI suggests categories, never balances.
struct StatementImportView: View {
    @EnvironmentObject private var model: LedgerModel
    let accountID: String
    @State private var statement: RHBStatement?
    @State private var picking = false
    @State private var busy = false
    @State private var confirmed = false
    @State private var useAI = false
    @AppStorage(YueJiAI.Feature.category.key) private var aiProvider = YueJiAI.provider(for: .category)
    @State private var message = ""
    @State private var error: String?
    @State private var undoBatch: String?
    @State private var task: Task<Void, Never>?
    @State private var importResult: StatementImportResult?
    @State private var classified = 0
    @State private var classificationTotal = 0
    private var account: BankAccount? { model.ledger.bankAccounts.first { $0.id == accountID } }
    private var isTNG: Bool { financialProvider(account?.institution ?? account?.automaticSource ?? "") == "TNG" }
    private var key: String { "statement-" + accountID }
    private func takeBack(_ batch: String) {
        model.perform(key: key, postRecurring: false, action: { try $0.undoStatementImport(batch: batch) }, completion: { _ in
            message = tr("已撤销导入。", "Import undone.", "Import dibatalkan."); error = nil; importResult = nil
        }, failure: { error = $0.localizedDescription })
    }
    private var working: Bool { busy || model.isWorking(key) }
    private var batches: [StatementBatch] {
        let notices = model.ledger.tngNotices.filter { $0.bankAccountID == accountID && StatementImportStamp.read($0) != nil }
        return Dictionary(grouping: notices, by: { StatementImportStamp.read($0)!.batch }).map { batch, items in
            StatementBatch(id: batch, date: StatementImportStamp.read(items[0])!.created, notices: items)
        }.sorted { $0.date > $1.date }.prefix(10).map { $0 }
    }
    private func day(_ date: Date) -> String {
        let f = DateFormatter(); f.calendar = RHBStatement.calendar; f.timeZone = RHBStatement.calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }
    private func lines(_ count: Int) -> String {
        count == 1 ? tr("1 笔", "1 line", "1 baris") : tr("\(count) 笔", LocalizedPhrase("\(count) lines"), "\(count) baris")
    }
    /// Laid out like every other entry; what is unclear about it stands under its day.
    private func waitingRow(_ notice: TNGNotice) -> some View {
        let duplicate: Bool = notice.possibleDuplicate == true
        return RecordRow(symbol: duplicate ? "doc.on.doc.fill" : "questionmark", color: IslandPalette.pumpkin, title: notice.party ?? sourceLabel(notice.provider)) {
            TransactionAmount(cents: notice.cents ?? 0, direction: notice.accountDirection)
        } details: {
            Text((duplicate ? tr("疑似重复", "Possible duplicate", "Kemungkinan pendua") + " · " : "") + recordDay(notice.date))
                .font(.footnote).foregroundStyle(.secondary)
            if let reason = notice.reviewReason { Text(reason).font(.footnote).foregroundStyle(.secondary) }
        }
    }
    var body: some View {
        Form {
            if let account {
                Section {
                    LedgerWorkflowHeading(title: account.name,
                        subtitle: statement == nil ? tr("导入交易，核对余额", "Import entries, check balances", "Import rekod, semak baki") : tr("文件已读取，核对后保存", "File ready. Review, then save.", "Fail sedia. Semak, kemudian simpan."),
                        symbol: statement == nil ? "doc.text" : "doc.text.magnifyingglass")
                    Button { picking = true } label: {
                        Label(tr("选择月结单 PDF", "Choose statement PDF", "Pilih PDF penyata"), systemImage: "doc.badge.plus")
                    }.buttonStyle(LedgerPrimaryActionStyle()).disabled(working)
                } footer: {
                    if isTNG {
                        Text(tr("选择完整的 TNG 交易历史 PDF，支持本机文字识别。", "Choose the complete TNG transaction-history PDF. Text recognition runs on device.", "Pilih PDF sejarah transaksi TNG lengkap. Pengecaman teks dijalankan setempat."))
                    } else {
                        Text(tr("支持已适配的 RHB、AmBank、HLB、Maybank、Ryt 主账户和 Wise MYR 文字版 PDF。", "Supports adapted RHB, AmBank, HLB, Maybank, Ryt main account and Wise MYR text PDFs.", "Menyokong PDF teks RHB, AmBank, HLB, Maybank, akaun utama Ryt dan Wise MYR yang disesuaikan."))
                    }
                }
                if let statement {
                    summary(statement, account: account)
                    Section {
                        Toggle(tr("确认尾号 \(statement.suffix) 是此账户", LocalizedPhrase("Confirm ••••\(statement.suffix) belongs to this account"), "Sahkan ••••\(statement.suffix) ialah akaun ini"), isOn: $confirmed)
                        if !statement.reviewOnly {
                            Toggle(tr("使用 AI 建议支出分类", "Suggest expense categories with AI", "Cadangkan kategori dengan AI"), isOn: $useAI)
                            if useAI { AIProviderPicker() }
                        }
                        Button { importRows(statement, account: account) } label: {
                            Label(statement.reviewOnly ? tr("保存为待确认", "Save for review", "Simpan untuk semakan") : tr("补录明确交易，其余待确认", "Add clear entries; review the rest", "Tambah rekod jelas; semak selebihnya"), systemImage: "checkmark.circle")
                        }.buttonStyle(LedgerPrimaryActionStyle()).disabled(!confirmed || working)
                    } footer: {
                        if statement.reviewOnly {
                            Text(tr("先保存待确认记录，不自动改变余额。重复导入会跳过已有记录。", "Saves entries for review without changing balances. Reimports skip existing entries.", "Simpan rekod untuk semakan tanpa mengubah baki. Import semula melangkau rekod sedia ada."))
                        } else {
                            Text(tr("AI 仅建议分类。疑似重复、转账和不明收款留待确认，期初前记录跳过。", "AI only suggests categories. Possible duplicates, transfers and unclear receipts await review; entries before opening are skipped.", "AI hanya mencadangkan kategori. Pendua, pindahan dan penerimaan tidak jelas menunggu semakan; rekod sebelum baki awal dilangkau."))
                        }
                    }.disabled(working)
                    Section {
                        DisclosureGroup(tr("查看原始交易（\(statement.rows.count)）", LocalizedPhrase("Review source entries (\(statement.rows.count))"), "Semak rekod asal (\(statement.rows.count))")) {
                            ForEach(statement.rows) { row in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.description).font(.subheadline)
                                    HStack {
                                        Text(day(row.date))
                                        TransactionAmount(cents: row.cents, direction: row.debit > 0 ? .outgoing : .incoming)
                                    }.font(.caption).monospacedDigit()
                                    if !row.detail.isEmpty { Text(row.detail).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
                if working {
                    Section {
                        if classificationTotal > 0 {
                            ThinMeter(value: Double(classified) / Double(max(classificationTotal, 1)), tint: IslandPalette.leaf).padding(.top, 6).listRowSeparator(.hidden)
                            Text(tr("分类建议 \(classified)/\(classificationTotal)，随后保存核对结果", LocalizedPhrase("Categories \(classified)/\(classificationTotal), then saving reconciliation"), "Kategori \(classified)/\(classificationTotal), kemudian simpan semakan")).font(.caption)
                        } else { ReadingRow(label: tr("正在核对并处理…", "Checking and processing…", "Menyemak dan memproses…"), size: 56) }
                    }
                }
                if let result = importResult {
                    Section {
                        let remaining = model.ledger.tngNotices.filter {
                            $0.bankAccountID == accountID && $0.status == "pending" && StatementImportStamp.read($0)?.batch == result.batch
                        }.count
                        HStack {
                            if remaining == 0 && result.existingPending == 0 {
                                DrawnCheckmark(color: IncomeStyle.tint).frame(width: 22, height: 22).id(result.batch)
                            } else {
                                Image(systemName: "clock.badge.exclamationmark").foregroundStyle(IslandPalette.pumpkin)
                            }
                            Text(tr("本次处理完成", "Processing complete", "Pemprosesan selesai")).font(.headline)
                        }
                        LabeledContent(tr("已匹配", "Matched", "Sepadan"), value: "\(result.matched)")
                        LabeledContent(tr("待确认", "Needs review", "Perlu semakan"), value: "\(remaining + result.existingPending)")
                        LabeledContent(tr("新增", "Added", "Ditambah"), value: "\(result.added)")
                        LabeledContent(tr("本次待确认中的疑似重复", "New pending · possible duplicates", "Tertunda baharu · kemungkinan pendua"), value: "\(result.possibleDuplicates)")
                        if result.skipped > result.matched + result.existingPending {
                            LabeledContent(tr("期初前跳过", "Before opening · skipped", "Sebelum baki awal · dilangkau"), value: "\(result.skipped - result.matched - result.existingPending)")
                        }
                    } footer: {
                        FootNote(tr("已匹配的是之前处理过的记录；疑似重复的还要你确认。", "Matched entries were handled before. Possible duplicates still need your review.", "Rekod sepadan telah diproses sebelum ini. Kemungkinan pendua masih perlu semakan anda."))
                    }.accessibilityIdentifier("statement.result")
                }
                if !message.isEmpty { Section { Text(message).foregroundStyle(.secondary) } }
                if let error {
                    Section {
                        Label(tr("暂时无法完成核对", "Could not complete the check", "Semakan belum dapat diselesaikan"), systemImage: "exclamationmark.circle").labelStyle(.tight)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(IslandPalette.pumpkin)
                        DisclosureGroup(tr("查看原因", "View reason", "Lihat sebab")) {
                            Text(error).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
                ForEach(batches) { batch in
                    Section {
                        let pendingCount = batch.notices.filter { $0.status == "pending" }.count
                        LabeledContent(tr("已处理", "Processed", "Diproses"), value: String(batch.notices.count - pendingCount))
                        if pendingCount > 0 {
                            LabeledContent(tr("待确认", "Needs review", "Perlu semakan")) { Text(String(pendingCount)).monospacedDigit().foregroundStyle(IslandPalette.pumpkin) }
                        }
                        ForEach(batch.notices.filter { $0.status == "pending" }) { notice in
                            NavigationLink { FinancialNoticeReviewView(id: notice.id) } label: {
                                waitingRow(notice)
                            }
                        }
                        Button(tr("撤销这次导入", "Undo this import", "Batal import ini"), role: .destructive) { undoBatch = batch.id }.disabled(working)
                            .confirmationDialog(tr("撤销这次导入？", "Undo this import?", "Batalkan import ini?"),
                                                isPresented: Binding(get: { undoBatch == batch.id }, set: { if !$0, undoBatch == batch.id { undoBatch = nil } }), titleVisibility: .visible) {
                                Button(tr("撤销导入", "Undo import", "Batal import"), role: .destructive) { takeBack(batch.id) }
                            } message: {
                                Text(tr("由它新增的记录会移除。", "The records it added are removed.", "Rekod yang ditambah akan dibuang."))
                            }
                    } header: {
                        Text(tr("导入于 ", "Imported ", "Diimport ") + dateLabel(batch.date) + " · " + lines(batch.notices.count))
                    } footer: {
                        FootNote(tr("待确认记录尚未影响余额。已编辑、确认或用于预算／转账的批次不能整体撤销。", "Pending entries do not affect the balance. A batch cannot be undone after its entries are edited, confirmed or used in budgets/transfers.", "Rekod menunggu semakan tidak menjejaskan baki. Kelompok yang diubah, disahkan atau digunakan dalam bajet/pindahan tidak boleh dibatalkan."))
                    }
                }
            } else {
                IslandEmptyState(title: tr("账户已删除", "Account was deleted", "Akaun telah dipadam"), mood: .sad).listRowBackground(Color.clear)
            }
        }
        .yuejiListSurface()
        .navigationTitle(tr("月结单核对", "Statement reconciliation", "Semakan penyata"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let issue): error = issue.localizedDescription
            }
        }
        .onDisappear { task?.cancel() }
    }
    @ViewBuilder private func summary(_ statement: RHBStatement, account: BankAccount) -> some View {
        Section {
            LabeledContent(tr("银行", "Bank", "Bank"), value: statement.provider)
            if !statement.verificationNote.isEmpty {
                Text(statement.verificationNote).font(.footnote).foregroundStyle(.secondary)
            }
            LabeledContent(tr("期间", "Period", "Tempoh"), value: day(statement.start) + " – " + day(statement.end))
            LabeledContent(statement.reviewOnly ? tr("推算期初", "Derived opening", "Baki awal dikira") : tr("月结单期初", "Statement opening", "Baki awal penyata"), value: money(statement.opening))
            LabeledContent(tr("期间入账", "Period credits", "Kredit tempoh")) {
                TransactionAmount(cents: statement.rows.reduce(0) { $0 + $1.credit }, direction: .incoming)
            }
            LabeledContent(tr("期间出账", "Period debits", "Debit tempoh")) {
                TransactionAmount(cents: statement.rows.reduce(0) { $0 + $1.debit }, direction: .outgoing)
            }
            LabeledContent(tr("月结单期末", "Statement closing", "Baki akhir penyata"), value: money(statement.closing))
            if let cutoff = RHBStatement.calendar.date(byAdding: .day, value: 1, to: statement.end),
               let balance = model.ledger.statementBalance(account, before: cutoff) {
                LabeledContent(tr("账本同期余额", "Ledger closing balance", "Baki akhir lejar"), value: money(balance))
                LabeledContent(tr("仍需核对差额", "Difference to reconcile", "Perbezaan untuk disemak"), value: money(statement.closing - balance))
            }
            if account.openingDate > statement.start {
                Text(tr("账户期初晚于月结单开始，较早记录已包含于期初余额，不会补录。请核对期初金额与时间。", "The account opens after this statement starts. Earlier entries are covered by the opening balance and will be skipped. Check that amount and time.", "Akaun bermula selepas penyata. Rekod terdahulu diliputi baki awal dan dilangkau. Semak amaun dan waktu awal.")).font(.caption).foregroundStyle(.secondary)
            }
            let review = model.ledger.statementReconciliation(statement, account: account)
            DisclosureGroup(tr("查看差额线索", "Review balance differences", "Semak perbezaan baki")) {
                if let difference = review.openingDifference, difference != 0 {
                    LabeledContent(tr("期初已存在差额", "Opening balance difference", "Perbezaan baki awal"), value: money(difference))
                }
                ForEach(review.pending) { notice in
                    NavigationLink { FinancialNoticeReviewView(id: notice.id) } label: {
                        LabeledContent(notice.possibleDuplicate ? tr("疑似重复", "Possible duplicate", "Kemungkinan pendua") : tr("待确认", "Needs review", "Perlu semakan"), value: (notice.party ?? notice.provider) + " · " + money(notice.cents ?? 0))
                    }
                }
                ForEach(review.unassigned) { notice in
                    NavigationLink { FinancialNoticeReviewView(id: notice.id) } label: {
                        LabeledContent(tr("未分配账户", "Unassigned account", "Akaun belum ditetapkan"), value: (notice.party ?? notice.provider) + " · " + money(notice.cents ?? 0))
                    }
                }
                ForEach(review.missing) { row in
                    LabeledContent(tr("月结单未关联", "Unlinked statement entry", "Rekod penyata belum dipautkan"), value: day(row.date) + " · " + money(row.cents))
                }
                if !review.possibleMatches.isEmpty {
                    LabeledContent(tr("可能已记账，需核对", "May already be recorded", "Mungkin sudah direkod"), value: String(review.possibleMatches.count))
                }
                Text(tr("这些是核对线索，不会自动抵消差额；也请检查期初余额和记账日期。", "These are review clues, not automatic adjustments. Also check the opening balance and entry dates.", "Ini petunjuk semakan, bukan pelarasan automatik. Semak juga baki awal dan tarikh rekod."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            FootNote(tr("差额不会直接覆盖账户余额。处理待确认记录后再核对。", "The difference never overwrites your balance. Review pending entries, then compare again.", "Perbezaan tidak menimpa baki. Semak rekod tertunda, kemudian banding semula."))
        }
    }
    private func load(_ url: URL) {
        task?.cancel(); statement = nil; confirmed = false; error = nil; message = ""; busy = true
        importResult = nil; classificationTotal = 0; classified = 0
        let store = LocalStore.shared
        let expectedProvider = financialProvider(account?.institution ?? account?.automaticSource ?? "")
        task = Task {
            defer { busy = false }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 10_000_000 else { throw RHBStatement.failure() }
                    return try RHBStatement.read(Data(contentsOf: url, options: .mappedIfSafe), expectedProvider: expectedProvider)
                }
                let parsed = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                guard store.isActive else { throw CancellationError() }
                statement = parsed
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
    private func importRows(_ statement: RHBStatement, account: BankAccount) {
        guard financialProvider(account.institution ?? account.automaticSource ?? "") == statement.provider,
              account.automaticSuffix == nil || account.automaticSuffix == statement.suffix else {
            error = tr("请选择月结单对应银行的账户，并核对设置中的账号尾号。", "Select an account at the statement's bank and check its configured suffix.", "Pilih akaun bank penyata ini dan semak akhiran akaun.")
            return
        }
        busy = true; error = nil; message = ""
        importResult = nil; classified = 0; classificationTotal = 0
        let store = LocalStore.shared, allowed = model.ledger.categoryNames, ai = useAI && !statement.reviewOnly
        let selectedProvider = aiProvider
        let texts = Array(Set(statement.rows.filter { $0.isExpense && $0.date >= account.openingDate && !model.ledger.seenEvents.contains($0.id) && !model.ledger.statementMayExist($0, accountID: account.id) }.map(\.analysisText))).sorted().prefix(100)
        classificationTotal = ai ? texts.count : 0
        task = Task {
            defer { busy = false }
            var categories: [String: String] = [:], aiFailed = false
            if ai {
                for text in texts {
                    do {
                        try Task.checkCancellation()
                        guard store.isActive, aiProvider == selectedProvider else { throw CancellationError() }
                        let data = try await CloudAccount.shared.assistant(mode: "classify", text: text, categories: allowed)
                        let answer = try JSONDecoder().decode(AssistantResult.self, from: data)
                        if allowed.contains(answer.category) { categories[text] = answer.category }
                        classified += 1
                    } catch is CancellationError { return }
                    catch { aiFailed = true; break }
                }
            }
            guard !Task.isCancelled, store.isActive, aiProvider == selectedProvider else { return }
            let suggestions = categories, fallback = aiFailed, storeFolder = store.folder
            model.perform(key: key, postRecurring: false, action: { ledger in
                guard LocalStore.shared.folder == storeFolder else { throw CancellationError() }
                return try ledger.importStatement(statement, account: account, categories: suggestions)
            }, completion: { result in
                importResult = result
                Feedback.play(.ready)
                message = tr("已补录 \(result.added) 笔，待确认 \(result.pending) 笔，跳过 \(result.skipped) 笔。", LocalizedPhrase("Added \(result.added), pending \(result.pending), skipped \(result.skipped)."), "Ditambah \(result.added), menunggu \(result.pending), dilangkau \(result.skipped).")
                if fallback { message += tr(" AI 暂不可用，未分类支出使用“其他”。", " AI unavailable; unclassified expenses use Other.", " AI tidak tersedia; perbelanjaan tanpa kategori menggunakan Lain-lain.") }
                confirmed = false
            }, failure: { error = $0.localizedDescription })
        }
    }
}
