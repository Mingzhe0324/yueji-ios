import SwiftUI
import UIKit

/// What the app wears on the Home Screen. iPhone shows the same icon on its notifications.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case moon, hello, night, classic
    var id: String { rawValue }

    /// Its icon set, drawn by `scripts/generate_icon.py`. The first is the app's own icon and has no name of its own.
    var iconSet: String? {
        switch self {
        case .moon: return nil
        case .hello: return "AppIconHello"
        case .night: return "AppIconNight"
        case .classic: return "AppIconClassic"
        }
    }
    /// The same icon as a picture, to show inside the app.
    var picture: String {
        switch self {
        case .moon: return "YueJiLogo"
        case .hello: return "IconHello"
        case .night: return "IconNight"
        case .classic: return "IconClassic"
        }
    }
    var title: String {
        switch self {
        case .moon: return tr("月亮", "Moon", "Bulan")
        case .hello: return tr("打招呼", "Hello", "Helo")
        case .night: return tr("夜晚", "Night", "Malam")
        case .classic: return tr("经典", "Classic", "Klasik")
        }
    }
    /// A set this version no longer has counts as the app's own icon.
    static func wearing(_ iconSet: String?) -> AppIconChoice { allCases.first { $0.iconSet == iconSet } ?? .moon }
    @MainActor static var current: AppIconChoice { wearing(UIApplication.shared.alternateIconName) }
}

/// An icon as it looks on the Home Screen: the one the app wears now, unless another is named.
struct AppIconPicture: View {
    var choice: AppIconChoice? = nil
    let size: CGFloat
    var body: some View {
        Image((choice ?? AppIconChoice.current).picture).resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
    }
}

/// Asks iPhone for another icon. From iOS 26.1 on it sometimes answers "Resource temporarily unavailable" while its own
/// message about the last change isn't done with, so one refusal isn't the end of it: it is asked again, a little later
/// each time.
enum AppIconChange {
    /// Seconds before each further try.
    static let patience: [Double] = [0.7, 1.4, 2.4]
    @MainActor static func wear(_ choice: AppIconChoice, waits: [Double] = patience,
                                ask: @MainActor (String?) async throws -> Void = { try await UIApplication.shared.setAlternateIconName($0) }) async throws {
        var left: ArraySlice<Double> = waits[...]
        while true {
            let began = Date()
            do { try await ask(choice.iconSet); PreviewMarks.note("icon \(choice.rawValue): taken after \(String(format: "%.2f", Date().timeIntervalSince(began))) s, state \(UIApplication.shared.applicationState.rawValue)"); return }
            catch {
                PreviewMarks.note("icon \(choice.rawValue): refused after \(String(format: "%.2f", Date().timeIntervalSince(began))) s, \(waits.count - left.count) tries before: \(String(describing: error as NSError)) worn \(UIApplication.shared.alternateIconName ?? "own")")
                guard let wait = left.popFirst() else { throw error }
                try await Task.sleep(for: .seconds(wait))
            }
        }
    }
}

/// The icons side by side in Settings. A tap makes one hop as the moon does and the ring glides to it; then iPhone says
/// that the icon has changed.
struct AppIconSection: View {
    @Environment(\.locale) private var uiLocale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var chosen: AppIconChoice = AppIconChoice.current
    /// iPhone kept the icon it had.
    @State private var refused = false
    @State private var hops: [AppIconChoice: Int] = [:]
    @State private var change: Task<Void, Never>?
    @Namespace private var glide
    /// Four in a row, or two by two when the names are large.
    private var rows: [[AppIconChoice]] {
        let all: [AppIconChoice] = AppIconChoice.allCases
        return typeSize.isAccessibilitySize ? [Array(all.prefix(2)), Array(all.dropFirst(2))] : [all]
    }

    var body: some View {
        let _ = uiLocale.identifier
        if UIApplication.shared.supportsAlternateIcons {
            Section {
                VStack(spacing: 16) {
                    ForEach(rows, id: \.first) { row in
                        HStack(alignment: .top, spacing: 4) {
                            ForEach(row) { choice in tile(choice) }
                        }
                    }
                }
                .padding(.vertical, 6)
                // Here, because the app's own message would wait behind Settings until they are closed.
                .alert(tr("图标没有换成", "The icon stayed as it was", "Ikon tidak bertukar"), isPresented: $refused) {
                    Button("OK") {}
                } message: {
                    Text(tr("iPhone 现在没有接受更换。重启 iPhone 后再选一次，通常就可以了。", "iPhone didn't accept the change. Restarting your iPhone and choosing it again usually helps.", "iPhone tidak menerima perubahan ini. Mulakan semula iPhone dan pilih sekali lagi, biasanya ia berjaya."))
                }
            } header: {
                Text(tr("应用图标", "App icon", "Ikon aplikasi"))
            } footer: {
                Text(tr("通知也用这个图标。", "Notifications show this icon too.", "Notifikasi juga menunjukkan ikon ini."))
            }
        }
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let on: Bool = choice == chosen
        return Button { choose(choice) } label: {
            VStack(spacing: 7) {
                AppIconPicture(choice: choice, size: 60)
                    .modifier(IconHop(beat: hops[choice, default: 0]))
                    .padding(6)
                    .background { if on { ring } }
                Text(choice.title)
                    .font(.footnote.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.primary : Color.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("settings.appIcon.\(choice.rawValue)")
    }
    private var ring: some View {
        RoundedRectangle(cornerRadius: 19, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: 2.5)
            .matchedGeometryEffect(id: "ring", in: glide)
    }

    private func choose(_ choice: AppIconChoice) {
        if !reduceMotion && ElegantMotion.enabled { hops[choice, default: 0] += 1 }
        Feedback.play(.moon)
        guard choice != chosen else { return }
        withAnimation(ElegantMotion.allowed(.spring(duration: 0.45, bounce: 0.26))) { chosen = choice }
        change?.cancel()
        change = Task {
            // The system's message covers the page, so the hop comes first. Of several taps only the last one counts.
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, choice != AppIconChoice.current else { return }
            do { try await AppIconChange.wear(choice) }
            catch {
                // Another tap has taken over.
                guard !Task.isCancelled else { return }
                withAnimation(ElegantMotion.allowed(.spring(duration: 0.45, bounce: 0.2))) { chosen = AppIconChoice.current }
                Feedback.play(.refused)
                refused = true
            }
        }
    }
}

/// Down, up with a stretch, a soft landing: the moon's own hop, for an icon.
private struct IconHop: ViewModifier {
    let beat: Int
    struct Pose { var lift: Double = 0; var squash: Double = 0 }
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Pose(), trigger: beat) { view, pose in
            view
                .scaleEffect(x: 1 + 0.5 * pose.squash, y: 1 - 0.5 * pose.squash, anchor: .bottom)
                .offset(y: CGFloat(pose.lift))
        } keyframes: { _ in
            KeyframeTrack(\.squash) {
                CubicKeyframe(0.17, duration: 0.11)
                CubicKeyframe(-0.1, duration: 0.1)
                CubicKeyframe(0, duration: 0.12)
                CubicKeyframe(0.11, duration: 0.1)
                SpringKeyframe(0, duration: 0.5, spring: Spring(duration: 0.34, bounce: 0.5))
            }
            KeyframeTrack(\.lift) {
                LinearKeyframe(0, duration: 0.11)
                CubicKeyframe(-8, duration: 0.15)
                CubicKeyframe(0, duration: 0.15)
                LinearKeyframe(0, duration: 0.4)
            }
        }
    }
}
