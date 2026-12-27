import SwiftUI

/// The app opens: its icon and its name, then the app. Silent, and over in half a second once the ledger is read.
struct BrandOpeningView: View {
    /// Whether the ledger has loaded. It never opens onto a blank page.
    var ready = true
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("playfulAnimations") private var playful = true
    @State private var shown = false
    @State private var finished = false
    /// Mirrors `ready`, so that the running task sees it change.
    @State private var loaded = false
    private var moves: Bool { playful && !reduceMotion }
    var body: some View {
        ZStack {
            Color("LaunchBackground")
            VStack(spacing: 16) {
                AppIconPicture(size: 92)
                Text("MoneyTrack").font(.title2.weight(.bold))
            }
            .scaleEffect(shown || !moves ? 1 : 0.92)
            .opacity(shown || !moves ? 1 : 0)
        }
        .ignoresSafeArea()
        .onChange(of: ready, initial: true) { _, now in loaded = now }
        .task {
            withAnimation(moves ? .smooth(duration: 0.3) : nil) { shown = true }
            do {
                try await Task.sleep(for: .milliseconds(moves ? 520 : 130))
                while !loaded { try await Task.sleep(for: .milliseconds(50)) }
                finish()
            } catch { return }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("MoneyTrack")
        .accessibilityAction { finish() }
        .accessibilityHidden(finished)
    }
    private func finish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }
}
