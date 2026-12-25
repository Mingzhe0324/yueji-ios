// A small app for one question at a time; it drives itself and writes what happens to /tmp/lab.txt.
import SwiftUI
import UIKit

enum Lab {
    static let start = Date()
    static let variant: String = UserDefaults.standard.string(forKey: "variant") ?? "row.zoom"
    static func has(_ word: String) -> Bool { variant.split(separator: ".").contains { $0 == word } }
    static func note(_ text: String) {
        let line = String(format: "%6.2f ", Date().timeIntervalSince(start)) + variant + " | " + text + "\n"
        let url = URL(fileURLWithPath: "/tmp/lab.txt")
        if let file = try? FileHandle(forWritingTo: url) { file.seekToEndOfFile(); file.write(Data(line.utf8)); try? file.close() } else { try? Data(line.utf8).write(to: url) }
    }
    static var players = 0
}

@main struct LabApp: App {
    var body: some Scene { WindowGroup { LabRoot() } }
}
struct Story: Identifiable, Equatable { let year: Int; var id: Int { year } }
struct Shared: Identifiable { let id = UUID(); let url: URL }

struct LabRoot: View {
    var body: some View {
        TabView {
            LabPage().tabItem { Label("Overview", systemImage: "chart.pie.fill") }
            Text("Two").tabItem { Label("Ledger", systemImage: "list.bullet") }
        }
    }
}
struct Zoomed: ViewModifier {
    let id: String
    let space: Namespace.ID
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), Lab.has("zoom") { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}
struct Source: ViewModifier {
    let id: String
    let space: Namespace.ID
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), Lab.has("zoom") {
            content.matchedTransitionSource(id: id, in: space) { $0.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) }
        } else { content }
    }
}
struct LabPage: View {
    @Namespace private var space
    @State private var path = NavigationPath()
    @State private var outer: Story?
    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
                List {
                    ForEach(0..<(Lab.has("scroll") ? 9 : 5), id: \.self) { row in Section { Text("Row \(row)").frame(height: 44) } }
                    LabCard(space: space, outer: $outer).id("card")
                    ForEach(9..<30, id: \.self) { row in Section { Text("Row \(row)").frame(height: 44) } }
                }
                .task {
                    guard Lab.has("scroll") else { return }
                    try? await Task.sleep(for: .seconds(2))
                    Lab.note("scrolls"); withAnimation { reader.scrollTo("card", anchor: .center) }
                    try? await Task.sleep(for: .seconds(2))
                    Lab.note("scrolls away"); withAnimation { reader.scrollTo(25, anchor: .center) }
                }
            }
            .navigationTitle("Overview")
        }
        .fullScreenCover(item: $outer) { story in Player(story: story).modifier(Zoomed(id: "story", space: space)) }
    }
}
struct LabCard: View {
    let space: Namespace.ID
    @Binding var outer: Story?
    @State private var inner: Story?
    var body: some View {
        Section {
            Button("The year's story") { open() }
                .frame(maxWidth: .infinity, minHeight: 170)
                .background(Color.indigo)
                .modifier(Source(id: "story", space: space))
                .onGeometryChange(for: String.self) { geometry in
                    let place = geometry.frame(in: .global), page = geometry.bounds(of: .scrollView)
                    return "\(Int(place.minY)) to \(Int(place.maxY)), scroll view \(page.map { "\(Int($0.minY)) to \(Int($0.maxY))" } ?? "none")"
                } action: { if Lab.has("scroll") { Lab.note("the card is at " + $0) } }
                .task {
                    guard !Lab.has("scroll") else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    open()
                }
                .modifier(RowCover(inner: $inner, space: space))
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
    }
    private func open() {
        Lab.note("opens")
        if Lab.has("row") { inner = Story(year: 2026) } else { outer = Story(year: 2026) }
    }
}
struct RowCover: ViewModifier {
    @Binding var inner: Story?
    let space: Namespace.ID
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $inner) { story in Player(story: story).modifier(Zoomed(id: "story", space: space)) }
    }
}
struct Bars: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if Lab.has("plain") { content } else { content.environment(\.colorScheme, .dark).statusBarHidden().persistentSystemOverlays(.hidden) }
    }
}
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { Lab.note("share sheet made"); return UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
struct Player: View {
    let story: Story
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var number = 0
    @State private var sharing: Shared?
    @State private var began = Date()
    var body: some View {
        GeometryReader { space in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: sharing != nil)) { line in
                Canvas { context, size in
                    let time = line.date.timeIntervalSince(began)
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hue: 0.66, saturation: 0.8, brightness: 0.4)))
                    context.fill(Path(ellipseIn: CGRect(x: 60 + time * 12, y: 300, width: 60, height: 60)), with: .color(.yellow))
                }
            }
            .overlay { Text("Player \(number)").font(.largeTitle).foregroundStyle(.white) }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .modifier(Bars())
        .onAppear {
            if number == 0 { Lab.players += 1; number = Lab.players }
            Lab.note("player \(number) appears"); began = Date()
        }
        .onDisappear { Lab.note("player \(number) disappears") }
        .onChange(of: phase) { _, phase in Lab.note("player \(number): the app is \(phase)") }
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            guard Lab.players == 1 else { return }
            share()
            try? await Task.sleep(for: .seconds(4))
            Lab.note("player \(number) still shares: \(sharing != nil), players made: \(Lab.players)")
            sharing = nil
            if Lab.has("direct") { top()?.dismiss(animated: true) }
            try? await Task.sleep(for: .seconds(2))
            Lab.note("player \(number) closes, players made: \(Lab.players)")
            dismiss()
        }
        .sheet(item: $sharing) { picture in ShareSheet(items: [picture.url]).presentationDetents([.medium, .large]) }
    }
    private func top() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
    private func share() {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 640)).image { UIColor.systemIndigo.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 360, height: 640)) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lab.jpg")
        try? picture.jpegData(compressionQuality: 0.9)?.write(to: url)
        Lab.note("player \(number) shares")
        if Lab.has("direct") {
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            top()?.present(sheet, animated: true)
        } else { sharing = Shared(url: url) }
    }
}
