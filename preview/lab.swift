// A small app for one question at a time: which font does the line under a large title get? It writes what it finds to /tmp/lab.txt.
import SwiftUI
import UIKit

enum Lab {
    static let start = Date()
    static let variant: String = UserDefaults.standard.string(forKey: "variant") ?? "plain"
    static func has(_ word: String) -> Bool { variant.split(separator: ".").contains { $0 == word } }
    static func note(_ text: String) {
        let line = String(format: "%6.2f ", Date().timeIntervalSince(start)) + variant + " | " + text + "\n"
        let url = URL(fileURLWithPath: "/tmp/lab.txt")
        if let file = try? FileHandle(forWritingTo: url) { file.seekToEndOfFile(); file.write(Data(line.utf8)); try? file.close() } else { try? Data(line.utf8).write(to: url) }
    }
    static let words = "Good afternoon · Sat, 26 December"
}

@main struct LabApp: App {
    init() {
        if Lab.has("bar"), #available(iOS 26.0, *) {
            for bar in [UINavigationBar.appearance()] {
                let look = UINavigationBarAppearance()
                look.configureWithTransparentBackground()
                look.largeSubtitleTextAttributes = [.font: UIFont.preferredFont(forTextStyle: .footnote)]
                look.subtitleTextAttributes = [.font: UIFont.preferredFont(forTextStyle: .caption1)]
                bar.standardAppearance = look
                bar.scrollEdgeAppearance = look
            }
        }
    }
    var body: some Scene { WindowGroup { LabRoot() } }
}
struct Line: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if Lab.has("own") {
                content.toolbar { ToolbarItem(placement: .largeSubtitle) {
                    Text(Lab.words).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: Lab.has("wide") ? .infinity : nil, alignment: .leading)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Lab.note("own line at \($0)") }
                } }
            }
            else if Lab.has("place") {
                content.navigationSubtitle(Lab.has("none") ? "" : "Sat, 26 December")
                    .toolbar { ToolbarItem(placement: .largeSubtitle) {
                        Text(Lab.words).font(Lab.has("sub") ? .subheadline : .footnote).foregroundStyle(.secondary)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Lab.note("own line at \($0)") }
                    } }
            }
            else if Lab.has("footnote") { content.navigationSubtitle(Text(Lab.words).font(.footnote)) }
            else if Lab.has("sub") { content.navigationSubtitle(Text(Lab.words).font(.subheadline)) }
            else if Lab.has("string") { content.navigationSubtitle(Lab.words) }
            else if Lab.has("attr") { content.navigationSubtitle(Text(attributed)) }
            else { content.navigationSubtitle(Text(Lab.words)) }
        } else { content }
    }
    private var attributed: AttributedString {
        var words = AttributedString(Lab.words)
        words.uiKit.font = UIFont.preferredFont(forTextStyle: .footnote)
        return words
    }
}
struct LabRoot: View {
    @State private var spot = ScrollPosition(edge: .top)
    var body: some View {
        TabView {
            NavigationStack {
                List {
                    Text(Lab.words).font(.footnote)
                    Text(Lab.words).font(.subheadline)
                    Text(Lab.words).font(.custom("Helvetica", size: 12))
                    ForEach(0..<30, id: \.self) { Text("Row \($0)") }
                }
                .scrollPosition($spot)
                .navigationTitle("Overview")
                .modifier(Line())
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Set", systemImage: "gearshape") {} } }
            }
            .tabItem { Label("Overview", systemImage: "chart.pie.fill") }
        }
        .task {
            try? await Task.sleep(for: .seconds(2))
            look("rest")
            if Lab.has("scrolled") {
                for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { for window in scene.windows { scroll(window) } }
                try? await Task.sleep(for: .seconds(1.5))
                look("scrolled")
            }
        }
    }
    @MainActor private func scroll(_ view: UIView) {
        if let list = view as? UIScrollView, list.contentSize.height > 900 { list.setContentOffset(CGPoint(x: 0, y: 260), animated: true) }
        for one in view.subviews { scroll(one) }
    }
    @MainActor private func look(_ when: String) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { walk(window, when) }
        }
    }
    @MainActor private func walk(_ view: UIView, _ when: String) {
        if let label = view as? UILabel, let words = label.text, words.hasPrefix("Good") || words == "Overview" {
            Lab.note("\(when) \(type(of: view)) '\(words)' font \(label.font.fontName) \(label.font.pointSize) wide \(label.bounds.width) seen \(label.window != nil && label.alpha > 0) at \(label.convert(label.bounds, to: nil))")
            if let whole = label.attributedText, whole.length > 0 { Lab.note("   attributes \(whole.attributes(at: 0, effectiveRange: nil).map { "\($0.key.rawValue)=\($0.value)" }.joined(separator: "; ").prefix(300))") }
        }
        for one in view.subviews { walk(one, when) }
    }
}
