import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Foreground presentation only. The original notification and ledger records remain intact.
struct ForegroundLedgerNotice: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    let recordID: String?
    let kind: String?
    init(title: String, message: String, userInfo: [AnyHashable: Any]) {
        self.title = title; self.message = message
        if let record = userInfo["recordID"] as? String, !record.isEmpty,
           let kind = userInfo["recordKind"] as? String, ["expense", "notice", "recurring", "summary", "review", "friend", "shopping"].contains(kind) {
            self.recordID = record; self.kind = kind
        } else { self.recordID = nil; self.kind = nil }
    }
    var destination: [String: String]? {
        guard let recordID, let kind else { return nil }
        return ["recordID": recordID, "kind": kind, "action": "view"]
    }
}

/// What the message after saving says: what was saved and, in its second line, what that changed.
@MainActor enum SavedWords {
    /// The eye on the Overview hides amounts here too.
    static var hidden: Bool { UserDefaults.standard.bool(forKey: "hideOverviewAmounts") }
    static func payment(_ entry: Expense, hidden: Bool) -> String { amount(entry.purchaseDisplayCents, hidden: hidden) }
    static func amount(_ cents: Int, hidden: Bool) -> String {
        let saved: String = tr("已保存", "Saved", "Disimpan")
        return hidden ? saved : saved + " · " + money(cents)
    }
    /// For one of today's payments what is left to spend today, on a trip what its budget has left, for any other the shop.
    static func afterPayment(_ entry: Expense, ledger: Ledger, hidden: Bool, now: Date = Date()) -> String {
        if !hidden, let trip = ledger.trips.first(where: { $0.id == entry.tripID }) { return TripMath.leftWords(trip, spent: ledger.tripSpending(trip.id)) }
        let counts: Bool = entry.countsTowardDailyBudget && Calendar.app.isDate(entry.date, inSameDayAs: now)
        guard counts, !hidden, let today = TodayBudget(BudgetSnapshot(ledger: ledger, now: now), now: now) else { return entry.displayName }
        return TodaySpendingRow.leftTitle(today) + " " + money(abs(today.left))
    }
    /// Once money passed between friends: what is still open, or that nothing is.
    static func friend(_ balance: FriendBalance?, name: String) -> String {
        let owed: Int = balance?.owed ?? 0
        let payable: Int = balance?.payable ?? 0
        if owed == 0 && payable == 0 { return tr("和 \(name) 全部结清了", LocalizedPhrase("All settled with \(name)"), "Semua selesai dengan \(name)") }
        let rest: String = money(abs(owed - payable))
        if owed > payable { return tr("\(name) 还欠你 \(rest)", LocalizedPhrase("\(name) still owes you \(rest)"), "\(name) masih berhutang \(rest)") }
        if owed < payable { return tr("你还欠 \(name) \(rest)", LocalizedPhrase("You still owe \(name) \(rest)"), "Anda masih berhutang \(rest) kepada \(name)") }
        return tr("你和 \(name) 互欠的一样多", LocalizedPhrase("You and \(name) owe each other the same"), "Anda dan \(name) saling berhutang jumlah yang sama")
    }
}

struct BannerExpirationKey: Hashable {
    let id: UUID?
    let paused: Bool
}

enum LedgerBannerKind: Equatable { case undo, foreground, income, imported, saved }

extension LedgerModel {
    /// Presentation and expiry use the same priority so hidden messages keep their time.
    var activeBanner: LedgerBannerKind? {
        if !undoEntries.isEmpty { return .undo }
        if foregroundNotice != nil { return .foreground }
        if incomePrompt != nil { return .income }
        if newTNGCount > 0 { return .imported }
        if savedNotice != nil { return .saved }
        return nil
    }
}

@MainActor enum BannerTiming {
    // Give VoiceOver time to read the message and reach its actions.
    static var duration: TimeInterval { UIAccessibility.isVoiceOverRunning ? 12 : 4 }
    /// "Saved" with a button: long enough to read it and reach for the button.
    static var offerDuration: TimeInterval { UIAccessibility.isVoiceOverRunning ? 20 : 7 }
    /// A prompt with choices stays longer; letting it go is the same as "Not now".
    static var promptDuration: TimeInterval { UIAccessibility.isVoiceOverRunning ? 30 : 12 }
}

enum BannerSwipePolicy {
    static func accepts(translation: CGPoint, velocity: CGPoint) -> Bool {
        let vector = abs(translation.x) + abs(translation.y) > 2 ? translation : velocity
        return axis(translation: vector) != nil
    }
    enum Axis { case horizontal, upward }
    static func axis(translation: CGPoint) -> Axis? {
        if abs(translation.x) > abs(translation.y) * 1.25 { return .horizontal }
        if translation.y < 0 && abs(translation.y) > abs(translation.x) * 1.25 { return .upward }
        return nil
    }
    /// A reverse flick cancels an otherwise long drag; a short deliberate flick can dismiss.
    static func dismissalDirection(offset: CGFloat, velocity: CGFloat, width: CGFloat, cancelled: Bool = false) -> CGFloat? {
        guard !cancelled else { return nil }
        let threshold = min(140, max(72, width * 0.28))
        let reverses = offset * velocity < 0 && abs(velocity) > 450
        let projected = offset + velocity * 0.16
        if reverses && (projected * offset <= 0 || abs(projected) < threshold) { return nil }
        if abs(offset) >= threshold { return offset < 0 ? -1 : 1 }
        if abs(offset) >= 12 && abs(velocity) >= 650 && offset * velocity > 0 { return offset < 0 ? -1 : 1 }
        return nil
    }
}

/// UIKit owns the translation so finger movement doesn't publish changes into the app's view tree.
@MainActor final class BannerInteraction {
    var dragged = false
    var exiting = false
    var dismiss: (() -> Void)?
    var canActivate: Bool { !dragged && !exiting }
}

/// Observe the entire contact, including a downward drag rejected by the dismissal pan.
/// This recognizer never cancels the hosted button or the simultaneous pan.
@MainActor private final class BannerContact: UIGestureRecognizer {
    var contactBegan: (() -> Void)?
    var contactMoved: ((CGPoint) -> Void)?
    var contactEnded: (() -> Void)?
    private var origin: CGPoint?
    private var contacts = Set<UITouch>()
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        contacts.formUnion(touches)
        if origin == nil { origin = touches.first?.location(in: view); contactBegan?() }
        super.touchesBegan(touches, with: event)
        if state == .possible { state = .began }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let origin, let point = touches.first?.location(in: view) {
            contactMoved?(CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        }
        super.touchesMoved(touches, with: event)
        state = .changed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        contacts.subtract(touches)
        if contacts.isEmpty { contactEnded?(); state = .ended }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event); contactEnded?(); state = .cancelled
    }
    override func reset() { super.reset(); origin = nil; contacts.removeAll(); contactEnded?() }
}

@MainActor final class SwipeBannerController: UIViewController, UIGestureRecognizerDelegate {
    private let host: UIHostingController<AnyView>
    let interaction: BannerInteraction
    var reduceMotion: Bool
    var onDismiss: () -> Void
    var onInteraction: (Bool) -> Void
    private var animator: UIViewPropertyAnimator?
    private var initialOffset = CGPoint.zero
    private var axis: BannerSwipePolicy.Axis = .horizontal
    private var touching = false
    private var stopped = false
    init(content: AnyView, interaction: BannerInteraction, reduceMotion: Bool,
         onDismiss: @escaping () -> Void, onInteraction: @escaping (Bool) -> Void) {
        host = UIHostingController(rootView: content)
        self.interaction = interaction; self.reduceMotion = reduceMotion
        self.onDismiss = onDismiss; self.onInteraction = onInteraction
        super.init(nibName: nil, bundle: nil)
        interaction.dismiss = { [weak self] in self?.exit(direction: 1) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = false
        addChild(host)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.clipsToBounds = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1; pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false; pan.delaysTouchesEnded = false
        pan.delegate = self
        view.addGestureRecognizer(pan)
        let contact = BannerContact(target: nil, action: nil)
        contact.cancelsTouchesInView = false
        contact.delaysTouchesBegan = false; contact.delaysTouchesEnded = false
        contact.delegate = self
        contact.contactBegan = { [weak self] in self?.beginContact() }
        contact.contactMoved = { [weak self] in self?.movedContact(translation: $0) }
        contact.contactEnded = { [weak self] in self?.endContact() }
        view.addGestureRecognizer(contact)
    }
    // LedgerFeedbackHost owns insertion/removal fades. The controller only
    // animates gesture settlement and dismissal, avoiding two entrance layers.
    func update(content: AnyView) { host.rootView = content }
    func fittingSize(width: CGFloat) -> CGSize {
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(44, size.height))
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is BannerContact { return !interaction.exiting && !stopped }
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, !interaction.exiting, !stopped else { return false }
        return BannerSwipePolicy.accepts(translation: pan.translation(in: view), velocity: pan.velocity(in: view))
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer is BannerContact || otherGestureRecognizer is BannerContact
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // The host occupies only the card, never a full-screen gesture shield.
        view.bounds.contains(touch.location(in: view))
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(gestureRecognizer is BannerContact) && otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
    }
    private func setTouching(_ value: Bool) {
        guard !stopped else { return }
        guard touching != value else { return }
        touching = value; onInteraction(value)
    }
    func beginContact() {
        guard !interaction.exiting, !stopped else { return }
        interaction.dragged = false
        interruptAnimation()
        initialOffset = CGPoint(x: host.view.transform.tx, y: host.view.transform.ty)
        host.view.alpha = 1
        setTouching(true)
    }
    func movedContact(translation: CGPoint) {
        guard !stopped else { return }
        // Even a rejected vertical pan must not turn into a button tap at touch-up.
        if max(abs(translation.x), abs(translation.y)) > 10 { interaction.dragged = true }
    }
    func endContact() { setTouching(false) }
    private func interruptAnimation() {
        let transform = host.view.layer.presentation()?.affineTransform() ?? host.view.transform
        let alpha = host.view.layer.presentation()?.opacity ?? Float(host.view.alpha)
        stopAnimator()
        host.view.transform = transform; host.view.alpha = CGFloat(alpha)
    }
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        handlePan(state: pan.state, translation: pan.translation(in: view), velocity: pan.velocity(in: view))
    }
    func handlePan(state: UIGestureRecognizer.State, translation: CGPoint, velocity: CGPoint) {
        guard !interaction.exiting, !stopped else { return }
        switch state {
        case .began:
            interaction.dragged = true
            axis = BannerSwipePolicy.axis(translation: translation) ?? BannerSwipePolicy.axis(translation: velocity) ?? .horizontal
            // Recognition cancels the hosted button; retain this latch through touch-up as well.
            host.view.alpha = 1
            move(translation)
        case .changed:
            move(translation)
        case .ended, .cancelled, .failed:
            let upward = axis == .upward
            let offset = upward ? min(0, initialOffset.y + translation.y) : initialOffset.x + translation.x
            if let direction = BannerSwipePolicy.dismissalDirection(offset: offset, velocity: upward ? velocity.y : velocity.x,
                width: upward ? view.bounds.height : view.bounds.width, cancelled: state != .ended), !upward || direction < 0 {
                exit(direction: direction, upward: upward)
            } else {
                if reduceMotion { host.view.transform = .identity; host.view.alpha = 1 }
                else {
                    animate(duration: 0.28, spring: true) { [weak self] in
                        self?.host.view.transform = .identity; self?.host.view.alpha = 1
                    }
                }
            }
        default: break
        }
    }
    private func move(_ translation: CGPoint) {
        host.view.transform = axis == .upward
            ? CGAffineTransform(translationX: 0, y: min(0, initialOffset.y + translation.y))
            : CGAffineTransform(translationX: initialOffset.x + translation.x, y: 0)
    }
    private func animate(duration: TimeInterval, spring: Bool, changes: @escaping () -> Void, completion: (() -> Void)? = nil) {
        stopAnimator()
        let animation = spring ? UIViewPropertyAnimator(duration: duration, dampingRatio: 0.9, animations: changes)
            : UIViewPropertyAnimator(duration: duration, curve: .easeOut, animations: changes)
        animator = animation
        animation.addCompletion { [weak self, weak animation] position in
            if self?.animator === animation { self?.animator = nil }
            if position == .end { completion?() }
        }
        animation.startAnimation()
    }
    private func stopAnimator() {
        if animator?.state == .active { animator?.stopAnimation(true) }
        animator = nil
    }
    private func exit(direction: CGFloat, upward: Bool = false) {
        guard !interaction.exiting, !stopped else { return }
        interruptAnimation(); interaction.exiting = true
        host.view.isUserInteractionEnabled = false
        let window = view.window
        let frame = view.convert(view.bounds, to: window)
        let target = direction > 0 ? (window?.bounds.width ?? view.bounds.width) - frame.minX + 24 : -frame.maxX - 24
        animate(duration: reduceMotion ? 0.14 : 0.20, spring: false, changes: { [weak self] in
            guard let self else { return }
            if self.reduceMotion { self.host.view.alpha = 0 }
            else { self.host.view.transform = upward
                ? CGAffineTransform(translationX: 0, y: -frame.maxY - 24)
                : CGAffineTransform(translationX: target, y: 0) }
        }, completion: { [weak self] in
            // Consume the dismissing touch through the animation, then release the card's hit area.
            self?.view.isUserInteractionEnabled = false
            self?.onDismiss()
        })
    }
    func stop() {
        guard !stopped else { return }; stopped = true
        stopAnimator()
        interaction.dismiss = nil
        if touching {
            touching = false
            let ended = onInteraction
            // Dismantling may run during a SwiftUI update. Publish after that update, without a timed delay.
            Task { @MainActor in ended(false) }
        }
    }
}

@MainActor private struct SwipeBannerBridge: UIViewControllerRepresentable {
    let content: AnyView
    let interaction: BannerInteraction
    let reduceMotion: Bool
    let onDismiss: () -> Void
    let onInteraction: (Bool) -> Void
    func makeUIViewController(context: Context) -> SwipeBannerController {
        SwipeBannerController(content: content, interaction: interaction, reduceMotion: reduceMotion,
                              onDismiss: onDismiss, onInteraction: onInteraction)
    }
    func updateUIViewController(_ controller: SwipeBannerController, context: Context) {
        controller.reduceMotion = reduceMotion; controller.onDismiss = onDismiss; controller.onInteraction = onInteraction
        controller.update(content: content)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: SwipeBannerController, context: Context) -> CGSize? {
        let width = proposal.width ?? 340
        return uiViewController.fittingSize(width: width.isFinite ? max(1, min(520, width)) : 520)
    }
    static func dismantleUIViewController(_ controller: SwipeBannerController, coordinator: ()) { controller.stop() }
}

@MainActor struct SwipeDismissBanner<Content: View>: View {
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var interaction = BannerInteraction()
    let onDismiss: () -> Void
    var onInteraction: (Bool) -> Void = { _ in }
    @ViewBuilder let content: (BannerInteraction) -> Content
    var body: some View {
        // Forward app overrides through writable keys. Contrast and accessibility preferences
        // are read-only system values; the child UIHostingController reads them from iOS.
        // Pass Reduce Motion directly to the UIKit animation controller instead of overriding it.
        SwipeBannerBridge(content: AnyView(content(interaction)
            .environmentObject(model).environment(\.locale, locale).environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, typeSize).environment(\.layoutDirection, direction)),
            interaction: interaction, reduceMotion: reduceMotion, onDismiss: onDismiss, onInteraction: onInteraction)
    }
}

struct NotificationBannerSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency, contrast != .increased {
            // One system Liquid Glass surface, exactly like iOS 26/27 notifications,
            // without a second custom border/shadow or an extra interactive transform.
            content.glassEffect(.regular, in: shape)
        } else {
            content.background { shape.fill(IslandTheme.card) }
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.35 : 0.09), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(scheme == .dark ? 0.16 : 0.08), radius: 6, y: 2)
        }
    }
}
