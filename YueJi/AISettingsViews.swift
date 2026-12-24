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

struct AIFeaturesSettingsView: View {
    var body: some View {
        List {
            Section { AICategorySettings(explains: false) } footer: { AICategorySettings.Explanation() }
            Section {
                NavigationLink { TNGSetupView() } label: {
                    Label(tr("银行通知 AI", "Bank notification AI", "AI notifikasi bank"), systemImage: "building.columns")
                }
            }
        }.yuejiListSurface().underInlineTitle()
            .navigationTitle(tr("AI 功能", "AI features", "Ciri AI"))
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct AssistantResult: Decodable {
    let category: String
}

/// Each mounted field owns its request. SwiftUI cancels obsolete requests when
/// the text changes or a row disappears; manual selections always take priority.
struct AIClassificationRow: View {
    let text: String
    var merchant: String = ""
    var rememberedCategory: String? = nil
    let categories: [String]
    @Binding var category: String
    var manuallySelected: Bool = false
    var classifyInitial = false
    @AppStorage("aiAutomaticCategories") private var enabled = false
    @AppStorage(YueJiAI.Feature.category.key) private var aiProvider = YueJiAI.provider(for: .category)
    @State private var baseline: String?
    @State private var status = ""
    @State private var loading = false
    private var inputKey: String { String(merchant.count) + ":" + merchant + text }
    private var requestKey: String { aiProvider + String(enabled) + String(manuallySelected) + inputKey + categories.joined(separator: "\u{1F}") + (rememberedCategory ?? "") }
    private var speaks: Bool { enabled && (!status.isEmpty || manuallySelected || loading) }
    var body: some View {
        // The empty base keeps the request alive without taking any room while there is nothing to say.
        ZStack(alignment: .leading) {
            Color.clear.frame(height: 0)
            if speaks {
                HStack(spacing: 8) {
                    if loading { ProgressView().controlSize(.small) }
                    else { Image(systemName: "sparkles").foregroundStyle(.tint) }
                    Text(manuallySelected ? tr("已保留手动分类", "Keeping your category", "Kategori pilihan dikekalkan") : status)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .task(id: requestKey) {
            loading = false; status = ""
            if baseline == nil { baseline = classifyInitial || !enabled ? "" : inputKey; if !classifyInitial { return } }
            guard !manuallySelected, inputKey != baseline,
                  !(merchant + text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.count <= 1000, merchant.count <= 200 else { return }
            let submitted = text, submittedMerchant = merchant, previous = category
            do {
                try await Task.sleep(for: .milliseconds(900))
                // An explicitly remembered merchant category is useful when no
                // item description is available, and saves a cloud request.
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let rememberedCategory, categories.contains(rememberedCategory) {
                    try Task.checkCancellation()
                    category = rememberedCategory
                    status = tr("已使用记住的商户分类", "Used saved merchant category", "Kategori peniaga tersimpan digunakan")
                    return
                }
                guard enabled else { return }
                loading = true
                status = tr("正在识别分类…", "Finding a category…", "Mengenal pasti kategori…")
                let data = try await CloudAccount.shared.assistant(mode: "classify", text: submitted, categories: categories, merchant: submittedMerchant)
                let result = try JSONDecoder().decode(AssistantResult.self, from: data)
                try Task.checkCancellation()
                guard enabled, !manuallySelected, text == submitted, merchant == submittedMerchant, category == previous else { return }
                if result.category == "其他", previous != "其他" {
                    // "Other" says less than the category already there.
                    status = ""
                } else if categories.contains(result.category) {
                    category = result.category
                    status = tr("AI 已建议分类，可随时修改", "AI category suggested. You can change it.", "Kategori AI dicadangkan. Anda boleh menukarnya.")
                } else { status = tr("描述不够明确，请选择分类", "Please choose a category for this description.", "Sila pilih kategori untuk penerangan ini.") }
                loading = false
            } catch {
                guard !Task.isCancelled else { return }
                loading = false
                status = tr("所选 AI 暂不可用，可继续手动分类；不会自动切换云端。", "Selected AI unavailable. Choose manually; no automatic cloud fallback.", "AI pilihan tidak tersedia. Pilih secara manual; tiada pertukaran awan automatik.")
            }
        }
        .opacity(enabled && (!status.isEmpty || manuallySelected || loading) ? 1 : 0)
        .accessibilityHidden(!enabled)
    }
}

struct AIProviderPicker: View {
    @AppStorage private var provider: String
    init(feature: YueJiAI.Feature = .category) {
        _provider = AppStorage(wrappedValue: YueJiAI.provider(for: feature), feature.key)
    }
    @Environment(\.scenePhase) private var phase
    @State private var availability = ""
    var body: some View {
        Picker(tr("AI 引擎", "AI engine", "Enjin AI"), selection: $provider) {
            Text(tr("Apple 本机 · 默认", "Apple on-device · default", "Apple setempat · lalai")).tag("apple")
            Text(tr("Gemini 云端 · 可选", "Gemini cloud · optional", "Gemini awan · pilihan")).tag("gemini")
        }.accessibilityIdentifier("ai.provider")
            .task { availability = YueJiAI.availabilityText }
            .onChange(of: phase) { _, value in if value == .active { availability = YueJiAI.availabilityText } }
            .onChange(of: provider) { _, _ in availability = YueJiAI.availabilityText }
        // Where it runs and what that means, in one row: it is about the choice above, not three more settings.
        VStack(alignment: .leading, spacing: 6) {
        Label(YueJiAI.usesApple(provider)
              ? tr("本机处理", "On device", "Setempat")
              : tr("云端处理", "Cloud", "Awan"),
              systemImage: YueJiAI.usesApple(provider) ? "iphone" : "cloud").labelStyle(.tight)
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier("ai.processing.location")
        Text(YueJiAI.usesApple(provider)
             ? tr("这项功能在 iPhone 上处理，不会上传，也不会自动改用 Gemini。", "This feature works on your iPhone. Nothing is uploaded, and it never switches to Gemini by itself.", "Ciri ini berfungsi pada iPhone anda. Tiada yang dimuat naik, dan ia tidak bertukar ke Gemini sendiri.")
             : tr("这项功能的输入会发送到 Google Gemini；需要登录和联网，可能有额度或费用限制。", "This feature sends its input to Google Gemini. It needs sign-in and internet, and limits or charges may apply.", "Ciri ini menghantar inputnya ke Google Gemini. Ia memerlukan log masuk dan internet, serta mungkin ada had atau caj."))
            .font(.caption).foregroundStyle(.secondary)
        if YueJiAI.usesApple(provider) {
            Text(availability).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("ai.availability")
        }
        }
        .padding(.vertical, 4)
    }
}

struct AICategorySettings: View {
    /// What it does, in a card's footer where it has a page of its own; otherwise among the rows.
    struct Explanation: View {
        var body: some View {
            Text(AICategorySettings.uses + "\n\n" + AICategorySettings.order)
        }
    }
    var explains = true
    @AppStorage("aiAutomaticCategories") private var enabled = false
    var body: some View {
        AIProviderPicker()
        Toggle(isOn: $enabled) {
            Label(tr("AI 自动分类", "AI auto-categorization", "Pengkategorian AI"), systemImage: "sparkles")
        }
        if explains {
            Text(Self.uses).font(.footnote).foregroundStyle(.secondary)
            Text(Self.order).font(.footnote).foregroundStyle(.secondary)
        }
    }
    private static var uses: String {
        tr("根据商户和描述建议分类。你自己选的分类不会被改。", "Suggests a category from the shop and the description. What you choose yourself never changes.", "Mencadangkan kategori daripada kedai dan penerangan. Pilihan anda sendiri tidak berubah.")
    }
    private static var order: String {
        tr("自动记账先用你记住的商户，判断不了才问 AI。", "Automatic entries go by the shops you had remembered, and ask the AI only when those don't help.", "Rekod automatik mengikut kedai yang anda ingati, dan hanya bertanya AI apabila itu tidak membantu.")
    }
}
