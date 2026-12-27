import SwiftUI
import UniformTypeIdentifiers
import MapKit
import UserNotifications
import UIKit
import Vision
import VisionKit
#if canImport(FoundationModels)
import FoundationModels
#endif
import CoreImage
import PhotosUI
import CryptoKit

/// Only explicit MYR amounts and labelled merchant text are prefilled.
/// A transaction-list screenshot or ambiguous total is left for manual review.
struct ScreenshotPaymentDraft {
    var merchant = ""
    var amount = ""
    var date: Date?
    var parking = false
    var blocked = false
    static func parse(_ text: String) -> Self {
        var value = Self()
        value.date = ScannedReceipt.receiptDate(text)
        value.parking = text.range(of: #"(?i)\bparking\b|停车|泊车"#, options: .regularExpression) != nil
        value.blocked = text.range(of: #"(?i)\b(pending|failed|unsuccessful|cancelled|canceled|refund|refunded|reversed|cashback|received|top[ -]?up|reload|transfer)\b|失败|待处理|退款|转账|充值|收款"#, options: .regularExpression) != nil
        let regex = try! NSRegularExpression(pattern: #"(?i)\b(?:RM|MYR)\s*([0-9]+(?:,[0-9]{3})*\.[0-9]{2})(?![0-9])"#)
        let amounts = Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match -> String? in
            guard let range = Range(match.range(at: 1), in: text) else { return nil }
            let amount = String(text[range]).replacingOccurrences(of: ",", with: "")
            guard let cents = try? toCents(amount), cents > 0 else { return nil }
            return Currency.input(cents, "MYR")
        })
        if amounts.count == 1 { value.amount = amounts.first ?? "" }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let labels = ["merchant", "merchant name", "paid to", "商户", "商家", "peniaga"]
        for (index, line) in lines.enumerated() {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if labels.contains(parts[0].lowercased().trimmingCharacters(in: .whitespaces)) {
                let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : (index + 1 < lines.count ? lines[index + 1] : "")
                if name.count <= 200 { value.merchant = name }
                break
            }
        }
        return value
    }
}

struct ScreenshotAIDraft: Decodable {
    let merchant: String
    let amount: String
    let date: String
    let currency: String
    let kind: String
    let description: String
    let completed: Bool
    var eligible: Bool { completed && kind == "payment" && currency == "MYR" && (try? toCents(amount)).map { $0 > 0 } == true }
}

private struct ScreenshotQueueItem: Identifiable {
    let id = UUID()
    let photo: PhotosPickerItem
    var merchant = ""
    var amount = ""
    var thumbnail: UIImage?
    var loading = true
    var failed = false
    var saved = false
}

struct TransactionScreenshotBatchView: View {
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var photos: [PhotosPickerItem] = []
    @State private var loadedPhotos: [PhotosPickerItem] = []
    @State private var rows: [ScreenshotQueueItem] = []
    @State private var processing = false
    @State private var activeScreenshot: UUID?
    @Namespace private var cards
    private func picker(_ title: String) -> some View {
        PhotosPicker(selection: $photos, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .images) { Text(title) }
            .disabled(processing)
    }
    /// How far the reading is: one row, not one for every number.
    private var standing: some View {
        let read: Int = rows.filter { !$0.loading && !$0.failed }.count
        let looked: Int = rows.filter { !$0.loading }.count
        let kept: Int = rows.filter(\.saved).count
        let failures: Int = rows.filter(\.failed).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("已识别", "Read", "Dibaca") + " \(read)/\(rows.count)")
                Spacer()
                Text(tr("已保存", "Saved", "Disimpan") + " \(kept)")
            }.fontWeight(.semibold).monospacedDigit()
            ThinMeter(value: Double(looked) / Double(max(rows.count, 1)), tint: IslandPalette.leaf)
            if let activeScreenshot, let index = rows.firstIndex(where: { $0.id == activeScreenshot }) {
                Text(tr("正在处理", "Processing", "Memproses") + " \(index + 1)/\(rows.count)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if failures > 0 {
                Label(tr("需重试", "Retry needed", "Perlu cuba lagi") + " \(failures)", systemImage: "exclamationmark.circle").labelStyle(.tight)
                    .font(.footnote).foregroundStyle(IslandPalette.pumpkin)
            }
        }
        .padding(.vertical, 4)
    }
    var body: some View {
        List {
            if rows.isEmpty {
                IslandEmptyState(title: tr("用截图记账", "Record from screenshots", "Rekod daripada tangkapan skrin"),
                                 message: tr("最多选 10 张付款截图。金额和商户会先填好，你核对后保存。", "Pick up to 10 payment screenshots. The amount and shop are filled in; you check them and save.", "Pilih hingga 10 tangkapan skrin bayaran. Amaun dan peniaga diisi; anda semak dan simpan."), symbol: "photo.on.rectangle") {
                    picker(tr("选择截图", "Choose screenshots", "Pilih tangkapan skrin")).yuejiActionButton()
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    standing
                    picker(tr("重新选择", "Choose again", "Pilih semula"))
                } footer: {
                    FootNote(tr("重新选择会替换这份清单；已保存的账目不变。", "Choosing again replaces this list. Saved entries stay.", "Memilih semula menggantikan senarai ini. Rekod yang disimpan kekal."))
                }
            }
            ForEach(rows) { row in
                NavigationLink {
                    TransactionScreenshotView(initialPhoto: row.photo, onImported: {
                        if let index = rows.firstIndex(where: { $0.id == row.id }) { rows[index].saved = true }
                    }).yuejiZoom(id: row.id.uuidString, namespace: cards)
                } label: {
                    HStack(spacing: 14) {
                        if let image = row.thumbnail {
                            Image(uiImage: image).resizable().scaledToFit().frame(width: 58, height: 76).clipShape(RoundedRectangle(cornerRadius: 9))
                        } else {
                            Image(systemName: "doc.text.image").frame(width: 58, height: 76).foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.merchant.isEmpty ? tr("交易截图", "Transaction screenshot", "Tangkapan skrin transaksi") : row.merchant).font(.headline).lineLimit(2)
                            if row.loading {
                                if row.id == activeScreenshot {
                                    ReadingRow(label: tr("本机识别中", "Reading on device", "Membaca setempat"), size: 40)
                                } else {
                                    Label(tr("等待处理", "Queued", "Dalam giliran"), systemImage: "clock").labelStyle(.tight).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            else {
                                Label(row.saved ? tr("已保存", "Saved", "Disimpan") : (row.failed ? tr("识别失败，点击重试", "Reading failed; tap to retry", "Gagal membaca; ketik untuk cuba lagi") : tr("待核对", "Review needed", "Perlu semakan")), systemImage: row.saved ? "checkmark.circle.fill" : "doc.text.magnifyingglass").labelStyle(.tight)
                                    .font(.caption).foregroundStyle(row.saved ? IncomeStyle.tint : .secondary)
                            }
                            if let cents = try? toCents(row.amount), cents > 0 {
                                TransactionAmount(cents: cents, direction: .outgoing).font(.headline)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 8).yuejiZoomSource(id: row.id.uuidString, namespace: cards)
                }.disabled(processing || row.saved)
            }
        }.yuejiListSurface()
            .navigationTitle(tr("导入截图", "Import screenshots", "Import tangkapan skrin"))
            .task(id: photos) {
                guard photos != loadedPhotos else { return }
                rows = photos.map { ScreenshotQueueItem(photo: $0) }
                processing = true
                defer { processing = false; activeScreenshot = nil }
                for index in rows.indices {
                    activeScreenshot = rows[index].id
                    do {
                        guard let data = try await rows[index].photo.loadTransferable(type: Data.self), data.count <= 25_000_000,
                              let image = UIImage(data: data) else { throw unreadablePhoto() }
                        let thumbnail = image.preparingThumbnail(of: CGSize(width: 116, height: 152))
                        let text = try await ReceiptOCR.read(data)
                        try Task.checkCancellation()
                        let draft = ScreenshotPaymentDraft.parse(text)
                        withAnimation(reduceMotion || !ElegantMotion.enabled ? nil : .easeOut(duration: 0.25)) {
                            rows[index].thumbnail = thumbnail; rows[index].merchant = draft.merchant
                            rows[index].amount = draft.blocked ? "" : draft.amount; rows[index].loading = false
                        }
                    } catch is CancellationError { return }
                    catch {
                        guard !Task.isCancelled else { return }
                        rows[index].loading = false; rows[index].failed = true
                    }
                }
                loadedPhotos = photos
            }
    }
}

struct TransactionScreenshotView: View {
    var onImported: (() -> Void)? = nil
    init(initialPhoto: PhotosPickerItem? = nil, onImported: (() -> Void)? = nil) {
        _photo = State(initialValue: initialPhoto)
        self.onImported = onImported
    }
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var text = ""
    @State private var merchant = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var accountID: String?
    @State private var dateConfirmed = false
    @State private var dateRecognized = false
    @State private var completedPayment = false
    @State private var parking = false
    @State private var blocked = false
    @State private var busy = false
    @State private var digest = ""
    @State private var error: String?
    @State private var editor: Expense?
    @State private var aiRequest: UUID?
    @State private var aiStatus = ""
    @State private var paymentDescription = ""
    var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $photo, matching: .images) {
                    IslandRowLabel(title: tr("选择交易截图", "Choose transaction screenshot", "Pilih tangkapan skrin transaksi"), symbol: "photo.fill", color: IslandPalette.sky).faintWhenDisabled()
                }.disabled(busy).accessibilityIdentifier("screenshot.choose")
                if busy {
                    ReadingRow(label: tr("正在识别截图…", "Reading screenshot…", "Membaca tangkapan skrin…"))
                        .accessibilityIdentifier("screenshot.recognizing")
                }
            } footer: {
                FootNote(tr("导入单笔付款详情，例如 TNG 停车费。先在本机识别；也可选择 Gemini AI 协助，确认保存后才更新余额。", "Import one payment detail, such as TNG parking. Start with local recognition, optionally use Gemini AI, then review and save to update the balance.", "Import satu butiran bayaran seperti parkir TNG. Mulakan pengecaman setempat, pilih AI Gemini jika perlu, kemudian semak dan simpan untuk mengemas kini baki."))
            }
            if let image {
                Section {
                    HStack(spacing: 16) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: busy ? .infinity : 64, maxHeight: busy ? 180 : 88)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(tr("交易截图预览", "Transaction screenshot preview", "Pratonton tangkapan skrin transaksi"))
                        if !busy {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(merchant.isEmpty ? tr("待核对", "Review needed", "Perlu semakan") : merchant).font(.headline)
                                if !blocked, let cents = try? toCents(amount), cents > 0 {
                                    TransactionAmount(cents: cents, direction: .outgoing).font(.title2.bold())
                                }
                                if dateRecognized { Text(dateLabel(date)).font(.caption).foregroundStyle(.secondary) }
                            }.frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
                        }
                    }
                    DisclosureGroup(tr("查看原图", "View original image", "Lihat imej asal")) { Image(uiImage: image).resizable().scaledToFit() }
                    if !text.isEmpty {
                        DisclosureGroup(tr("识别文字", "Recognized text", "Teks dikenal pasti")) { Text(text).textSelection(.enabled) }
                    }
                }
                Section {
                    Button { aiRequest = UUID() } label: {
                        IslandRowLabel(title: tr("使用 Gemini AI 识别", "Recognize with Gemini AI", "Kenal pasti dengan AI Gemini"), symbol: "sparkles", color: IslandPalette.lavender).faintWhenDisabled()
                    }.disabled(busy)
                    if !aiStatus.isEmpty { Text(aiStatus).font(.footnote).accessibilityIdentifier("screenshot.ai.status") }
                } footer: {
                    FootNote(tr("点击后会将此截图发送给 Google Gemini，需要登录及联网，使用现有收据识别额度。AI 结果仍需核对。", "Tapping sends this screenshot to Google Gemini. Sign-in and internet are required; this uses your receipt recognition quota. Review the AI results.", "Mengetik menghantar tangkapan skrin ke Google Gemini. Log masuk dan internet diperlukan; menggunakan kuota pengecaman resit. Semak hasil AI."))
                }
                if busy {
                    Text(tr("正在读取商户、金额和日期", "Reading merchant, amount and date", "Membaca peniaga, amaun dan tarikh")).font(.footnote).foregroundStyle(.secondary)
                } else if blocked {
                    Text(tr("截图包含转账、收款、退款或未完成状态，请到对应功能核对，不能作为消费导入。", "This image mentions a transfer, receipt, refund or incomplete status. Review it in the appropriate feature, not as a purchase.", "Imej menyebut pindahan, penerimaan, pulangan atau status belum selesai. Semak dalam ciri berkaitan, bukan sebagai belian."))
                        .foregroundStyle(IslandPalette.pumpkin)
                } else {
                    Section(tr("核对付款", "Review payment", "Semak bayaran")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(tr("保存前请核对", "Review before saving", "Semak sebelum simpan"), systemImage: "checklist").labelStyle(.tight)
                                .font(.subheadline.weight(.semibold))
                            if !dateConfirmed {
                                Label(tr("日期待确认", "Confirm the date", "Sahkan tarikh"), systemImage: "calendar").labelStyle(.tight)
                            }
                            if accountID == nil {
                                Label(tr("付款账户待选择", "Choose the payment account", "Pilih akaun bayaran"), systemImage: "creditcard").labelStyle(.tight)
                            }
                            if !completedPayment {
                                Label(tr("付款状态待确认", "Confirm payment status", "Sahkan status bayaran"), systemImage: "doc.text.magnifyingglass").labelStyle(.tight)
                            }
                        }.font(.caption).foregroundStyle(.secondary)
                        NamedField(name: tr("商户", "Merchant", "Peniaga")) { TextField(tr("商户", "Merchant", "Peniaga"), text: $merchant) }
                        if merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Label(tr("商户待填写", "Merchant needed", "Peniaga diperlukan"), systemImage: "exclamationmark.circle").labelStyle(.tight).font(.caption).foregroundStyle(IslandPalette.pumpkin)
                        }
                        NamedField(name: tr("金额", "Amount", "Amaun"), unit: "RM") {
                            TextField("0.00", text: $amount).keyboardType(.decimalPad).monospacedDigit()
                        }
                        if (try? toCents(amount)).map({ $0 > 0 }) != true {
                            Label(tr("请核对并填写有效金额", "Enter a valid amount from the image", "Isi amaun sah daripada imej"), systemImage: "exclamationmark.circle").labelStyle(.tight).font(.caption).foregroundStyle(IslandPalette.pumpkin)
                        }
                        Text(tr("金额留空表示未找到唯一的马币金额，请按原图填写。", "An empty amount means no unique MYR amount was found. Enter it from the image.", "Amaun kosong bermakna tiada amaun MYR unik ditemui. Isi berdasarkan imej.")) .font(.caption)
                        DatePicker(tr("付款日期", "Payment date", "Tarikh bayaran"), selection: $date, in: ...Date(), displayedComponents: .date)
                        if !dateRecognized {
                            Text(tr("未识别到有效日期，暂显示今天，请按原图修改。", "No valid date found. Today is shown temporarily; check the image.", "Tiada tarikh sah ditemui. Hari ini dipaparkan sementara; semak imej.")).font(.caption).foregroundStyle(.secondary)
                        }
                        Toggle(tr("已核对原图日期", "Date checked against image", "Tarikh disemak dengan imej"), isOn: $dateConfirmed)
                        BankAccountPicker(selection: $accountID, side: .from)
                        Toggle(tr("已核对：单笔已完成的马币消费，不是转账或收款", "Checked: one completed MYR purchase, not a transfer or receipt", "Disemak: satu belian MYR selesai, bukan pindahan atau penerimaan"), isOn: $completedPayment)
                        Button(tr("继续编辑账目", "Continue to entry editor", "Teruskan ke editor rekod")) {
                            do {
                                let cents = try toCents(amount)
                                guard cents > 0 else { throw reviewError("请填写大于零的金额。", "Enter an amount above zero.", "Masukkan amaun melebihi sifar.") }
                                var entry = Expense(bankAccountID: accountID, id: "screenshot-" + digest, merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines), cents: cents, date: date,
                                                    category: guessCategory(merchant, description: parking ? "parking" : ""), source: "交易截图")
                                entry.entryDescription = paymentDescription.isEmpty ? (parking ? tr("停车费", "Parking fee", "Bayaran parkir") : nil) : paymentDescription
                                editor = entry
                            } catch { self.error = error.localizedDescription }
                        }
                            .buttonStyle(LedgerPrimaryActionStyle()).disabled(busy || !dateConfirmed || !completedPayment || accountID == nil || merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amount.isEmpty)
                    }.transition(.opacity)
                }
            }
        }.yuejiListSurface().numberPadBar()
            .animation(reduceMotion || !ElegantMotion.enabled ? nil : .easeInOut(duration: 0.24), value: busy)
            .navigationTitle(tr("导入交易截图", "Import transaction screenshot", "Import tangkapan skrin transaksi"))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: photo) {
                guard let photo else { return }
                let store = LocalStore.shared
                busy = true; image = nil; text = ""; completedPayment = false; dateConfirmed = false
                merchant = ""; amount = ""; paymentDescription = ""; aiStatus = ""; blocked = false; dateRecognized = false; parking = false; date = Date()
                defer { busy = false }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self), data.count <= 25_000_000,
                          let decoded = UIImage(data: data) else { throw unreadablePhoto() }
                    try Task.checkCancellation()
                    image = decoded
                    digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    let recognized = try await ReceiptOCR.read(data)
                    try Task.checkCancellation()
                    guard store.isActive else { image = nil; return }
                    guard !recognized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw unreadablePhoto() }
                    let parsed = ScreenshotPaymentDraft.parse(recognized)
                    dateRecognized = parsed.date.map { $0 <= Date() } ?? false
                    digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    image = decoded; text = String(recognized.prefix(16000)); merchant = parsed.merchant; amount = parsed.amount
                    date = min(parsed.date ?? Date(), Date()); parking = parsed.parking; blocked = parsed.blocked
                } catch is CancellationError { image = nil }
                catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
            .task(id: aiRequest) {
                guard aiRequest != nil, let image else { return }
                let store = LocalStore.shared
                busy = true; completedPayment = false; dateConfirmed = false
                aiStatus = tr("AI 正在分析截图…", "AI is analyzing the screenshot…", "AI sedang menganalisis tangkapan skrin…")
                defer { busy = false }
                do {
                    let scale = min(1, 2000 / max(image.size.width, image.size.height))
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
                    let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
                        UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
                        image.draw(in: CGRect(origin: .zero, size: size))
                    }
                    guard let jpeg = resized.jpegData(compressionQuality: 0.85), jpeg.count <= 4_000_000 else { throw unreadablePhoto() }
                    let response = try await CloudAccount.shared.recognizeReceipt(image: jpeg, transaction: true)
                    let draft = try JSONDecoder().decode(ScreenshotAIDraft.self, from: response)
                    try Task.checkCancellation()
                    guard store.isActive else { return }
                    blocked = !draft.eligible
                    merchant = draft.merchant; amount = draft.amount; paymentDescription = draft.description
                    let parsedDate = ScannedReceipt.receiptDate(draft.date)
                    dateRecognized = parsedDate.map { $0 <= Date() } ?? false
                    date = min(parsedDate ?? Date(), Date())
                    aiStatus = draft.eligible
                        ? tr("AI 已识别，请核对后继续。", "AI recognition complete. Review before continuing.", "Pengecaman AI selesai. Semak sebelum meneruskan.")
                        : tr("AI 无法确认这是单笔已完成的马币消费，暂不允许作为消费导入。", "AI could not confirm one completed MYR purchase. Purchase import is blocked.", "AI tidak dapat mengesahkan satu belian MYR selesai. Import belian disekat.")
                } catch is CancellationError { }
                catch {
                    aiStatus = tr("AI 识别未完成，保留之前的结果。", "AI recognition failed; previous results are preserved.", "Pengecaman AI gagal; hasil terdahulu dikekalkan.")
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
            .sheet(item: $editor) { draft in
                ExpenseEditor(original: nil, initialDraft: draft, onSaved: { image = nil; photo = nil; text = ""; onImported?() })
                    .environmentObject(model)
            }
            .alert(tr("无法导入", "Unable to import", "Tidak dapat mengimport"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil; photo = nil }
            } message: { Text(error ?? "") }
    }
}
