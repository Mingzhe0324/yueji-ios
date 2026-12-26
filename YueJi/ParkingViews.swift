import SwiftUI
import PhotosUI
import MapKit
import UserNotifications
import CryptoKit
import CoreMotion
import Combine

/// Conservative detector: location alone never proves that the car moved.
struct ParkingDetection {
    enum Motion { case driving, walking, stationary, unknown }
    enum Event { case parked(CLLocation), departed(Date) }
    var parkedAt: CLLocation?
    private var last: Date?
    private var driveStart: Date?
    private var lastDrive: Date?
    private var stop: CLLocation?
    private var returnedAt: Date?
    private var departure: Date?
    /// When the motion history saw the drive away begin, if the phone left the car's area in a vehicle with GPS off.
    private var drivingSince: Date?

    /// The phone came back into the area around the parked car while GPS was off. The fixes that follow decide the rest.
    mutating func cameBack(at time: Date) {
        guard parkedAt != nil else { return }
        last = nil; returnedAt = time; departure = nil; drivingSince = nil
    }
    /// The phone left the area around the parked car in a vehicle while GPS was off, as when the car stayed overnight
    /// near home. The fixes that follow must still show the drive; the departure is then dated from `start`, when the
    /// motion history first saw the phone driving.
    mutating func leftInCar(at time: Date, drivingSince start: Date) {
        guard parkedAt != nil else { return }
        last = nil; returnedAt = time; departure = nil; drivingSince = start
    }
    mutating func sample(_ location: CLLocation, motion: Motion, now: Date) -> Event? {
        let time = location.timestamp
        guard ExpensePlace.usableAutomaticFix(accuracy: location.horizontalAccuracy, capturedAt: time, now: now),
              location.speed >= 0, CLLocationCoordinate2DIsValid(location.coordinate) else {
            // A rough or old fix proves nothing, but it does not undo a return to the car either: the first fixes after
            // GPS starts are often cached or coarse.
            departure = nil; driveStart = nil; lastDrive = nil; stop = nil; return nil
        }
        if let last, time <= last { return nil }
        if let last, time.timeIntervalSince(last) > 90 {
            driveStart = nil; lastDrive = nil; stop = nil; returnedAt = nil; departure = nil; drivingSince = nil
        }
        last = time
        if let parkedAt {
            let distance = location.distance(from: parkedAt)
            if distance <= 80 { returnedAt = time; drivingSince = nil }
            guard let returnedAt, time.timeIntervalSince(returnedAt) <= 300,
                  motion == .driving, location.speed >= 4.5 else { departure = nil; return nil }
            if departure == nil { departure = time }
            if let departure, time.timeIntervalSince(departure) >= 30, distance >= 150 {
                let start = min(departure, drivingSince ?? departure)
                self = ParkingDetection()
                return .departed(start)
            }
            return nil
        }
        if motion == .driving && location.speed >= 4.5 {
            if driveStart == nil { driveStart = time }
            if time.timeIntervalSince(driveStart!) >= 60 { lastDrive = time }
            stop = nil
            return nil
        }
        guard let lastDrive, time.timeIntervalSince(lastDrive) <= 600 else {
            driveStart = nil; stop = nil; return nil
        }
        if location.speed <= 1.5 && stop == nil { stop = location }
        guard let stop else { return nil }
        if location.distance(from: stop) > 150 { self.stop = nil; return nil }
        if motion == .walking && time.timeIntervalSince(stop.timestamp) >= 60 {
            parkedAt = stop; returnedAt = nil; departure = nil
            return .parked(stop)
        }
        return nil
    }
}

/// When GPS runs in low-power detection. It is off until a drive or a return to the car opens a window, and every fix at
/// driving speed keeps the window open for another ten minutes, so GPS lasts a whole drive however long it is.
struct ParkingGPSWindow {
    /// Ten minutes matches the detector, which only accepts a stop within ten minutes of driving.
    static let length: TimeInterval = 600
    static let drivingSpeed: CLLocationSpeed = 4.5
    private(set) var on = false
    private(set) var until = Date.distantPast
    /// Opens or lengthens the window. True when GPS must be switched on now.
    mutating func open(until end: Date) -> Bool {
        until = max(until, end)
        guard !on else { return false }
        on = true
        return true
    }
    /// True when GPS must be switched off now.
    mutating func close() -> Bool {
        until = .distantPast
        guard on else { return false }
        on = false
        return true
    }
    /// A fix at driving speed keeps an open window going from the moment of that fix.
    mutating func saw(speed: CLLocationSpeed, at time: Date) {
        guard on, speed >= Self.drivingSpeed else { return }
        until = max(until, time.addingTimeInterval(Self.length))
    }
    func runOut(now: Date) -> Bool { on && now >= until }
}

/// One motion-history record, reduced to what parking needs, so the rules can be tested without the motion chip.
struct ParkingMotionSample: Equatable {
    var start: Date
    var automotive = false
    var walking = false
    var stationary = false
    var confident = true
    init(start: Date, automotive: Bool = false, walking: Bool = false, stationary: Bool = false, confident: Bool = true) {
        self.start = start; self.automotive = automotive; self.walking = walking; self.stationary = stationary; self.confident = confident
    }
    init(_ event: CMMotionActivity) {
        self.init(start: event.startDate, automotive: event.automotive, walking: event.walking,
                  stationary: event.stationary, confident: event.confidence != .low)
    }
    var motion: ParkingDetection.Motion {
        guard confident else { return .unknown }
        if automotive && !walking { return .driving }
        if walking && !automotive { return .walking }
        return stationary ? .stationary : .unknown
    }
}

/// What the motion history says when iOS wakes the app with GPS off.
enum ParkingMotionHistory {
    /// A significant move: GPS is worth starting only if the phone was in a vehicle in the last five minutes.
    static let recentDrive: TimeInterval = 300
    /// Leaving the parked car's area: how far back to look for the drive away.
    static let leaving: TimeInterval = 900
    static func droveRecently(_ samples: [ParkingMotionSample]) -> Bool {
        samples.contains { $0.confident && $0.automotive }
    }
    static func latest(_ samples: [ParkingMotionSample]) -> ParkingDetection.Motion {
        samples.filter(\.confident).max { $0.start < $1.start }?.motion ?? .unknown
    }
    /// The phone left the area around the parked car. Returns when the drive away began if the phone moved in a vehicle
    /// after parking and is not walking now; nil when the person walked away, even if they drove in a few minutes earlier.
    static func droveAway(_ samples: [ParkingMotionSample], parkedAt: Date) -> Date? {
        let settled = parkedAt.addingTimeInterval(120)
        let confident = samples.filter(\.confident).sorted { $0.start < $1.start }
        guard let now = confident.last, now.motion != .walking else { return nil }
        return confident.first { $0.start >= settled && $0.automotive && !$0.stationary }?.start
    }
}

extension ParkingSession {
    /// The parked car's position when it is precise enough (50 m) for automatic detection. Timers placed by hand, or
    /// with a rough position, are ended by hand.
    var reliablePin: CLLocation? {
        guard let place, let lat = place.latitude, let lon = place.longitude, place.valid, (place.accuracyMeters ?? 1000) <= 50 else { return nil }
        return CLLocation(latitude: lat, longitude: lon)
    }
}

/// Low-power detection. GPS is off most of the time: a significant move (cell and Wi-Fi changes), walking back into
/// the area around a parked car, or leaving it in a vehicle wakes the app, and GPS then runs only for a window while
/// driving or returning to the car.
@MainActor
final class AutomaticParking: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = AutomaticParking()
    @Published private(set) var enabled = false
    @Published private(set) var message = ""
    private let location = CLLocationManager()
    private let activity = CMMotionActivityManager()
    private var motion = ParkingDetection.Motion.unknown
    private var detector = ParkingDetection()
    private var store: ParkingStore?
    private var sessionID: String?
    private var running = false
    /// Whether GPS is on, and until when. A drive or a return to the car moves the end later.
    private var gps = ParkingGPSWindow()
    private var watchdog: Task<Void, Never>?
    private var sessionsWatch: AnyCancellable?
    private static let lastScopeKey = "parking.auto.lastScope"
    private static let carRegion = "parking.auto.car"
    private static let window = ParkingGPSWindow.length
    private var key: String { "parking.auto." + (store?.scope ?? "") }

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.distanceFilter = 5
        location.activityType = .otherNavigation
        location.pausesLocationUpdatesAutomatically = false
        // The blue Dynamic Island / status bar pill looked like a navigation app running.
        location.showsBackgroundLocationIndicator = false
    }
    func configure(scope: String?) {
        guard scope != store?.scope else { return }
        stopMonitoring()
        // Signed out: no account's timer may stay on the Lock Screen. A new account's load() syncs its own.
        if scope == nil { ParkingLiveActivity.endAll(); UserDefaults.standard.removeObject(forKey: Self.lastScopeKey) }
        store = scope.map { ParkingStore.shared(scope: $0) }
        do { try store?.load() } catch {
            // Forget the account so the next time the app opens reads it again, instead of leaving detection off.
            message = error.localizedDescription; enabled = false; store = nil; return
        }
        enabled = store != nil && UserDefaults.standard.bool(forKey: key)
        if let scope { UserDefaults.standard.set(scope, forKey: Self.lastScopeKey) }
        resume()
    }
    /// iOS relaunches the app in the background for a significant move or the parked car's area, before any screen or
    /// account has loaded. The last signed-in account's detection carries on; signing out forgets it.
    func restoreAfterLaunch() {
        guard store == nil, let scope = UserDefaults.standard.string(forKey: Self.lastScopeKey) else { return }
        configure(scope: scope)
    }
    func setEnabled(_ value: Bool) {
        guard store != nil else { return }
        enabled = value; UserDefaults.standard.set(value, forKey: key)
        if !value { stopMonitoring(); message = ""; return }
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        resume()
    }
    func requestBackgroundPermission() { location.requestAlwaysAuthorization() }
    func resume() {
        guard enabled, store != nil else { return }
        guard CMMotionActivityManager.isActivityAvailable() else {
            message = tr("此设备不支持运动识别，请手动计时。", "Motion detection unavailable. Use manual timing.", "Pengesanan gerakan tiada. Guna pemasa manual."); return
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus),
              location.accuracyAuthorization == .fullAccuracy,
              ![.denied, .restricted].contains(CMMotionActivityManager.authorizationStatus()) else {
            stopMonitoring()
            message = tr("请在系统设置允许精确定位与运动健身。", "Allow precise location and Motion & Fitness in Settings.", "Benarkan lokasi tepat dan Gerakan & Kecergasan dalam Tetapan."); return
        }
        // iOS forces the location pill for background updates under When In Use, whatever
        // showsBackgroundLocationIndicator says. Only Always permission tracks in the background.
        let background = location.authorizationStatus == .authorizedAlways
        location.allowsBackgroundLocationUpdates = background
        message = background
            ? tr("自动识别已开启 · 省电模式：只在开车或回到车旁时使用 GPS", "Detection on · low power: GPS only while driving or walking back to the car", "Pengesanan aktif · jimat kuasa: GPS hanya semasa memandu atau kembali ke kereta")
            : tr("目前只在打开月记时识别。要在后台识别，请把定位权限改为“始终”。", "Detection only runs while YueJi is open. Set location access to Always to detect in the background.", "Pengesanan hanya berjalan semasa YueJi dibuka. Tetapkan akses lokasi kepada Sentiasa untuk mengesan di latar.")
        if background {
            // Coming from While Using, GPS may still be on with no end; Always switches to low-power watching.
            if gps.until == .distantFuture { stopTracking() }
            location.startMonitoringSignificantLocationChanges()
        } else {
            // While Using: the app is open, so GPS can simply run until it goes to the background.
            startTracking(until: .distantFuture)
        }
        if sessionsWatch == nil {
            sessionsWatch = store?.$sessions.map { $0.first(where: { $0.endedAt == nil })?.id }.removeDuplicates()
                .sink { [weak self] _ in Task { @MainActor [weak self] in self?.watchCar() } }
        }
        watchCar()
        guard !running else { return }
        running = true
        activity.startActivityUpdates(to: .main) { [weak self] event in
            let value = event.map { ParkingMotionSample($0).motion } ?? .unknown
            Task { @MainActor [weak self] in self?.observe(value) }
        }
    }
    private func observe(_ value: ParkingDetection.Motion) {
        motion = value
        if value == .driving { startTracking(until: Date().addingTimeInterval(Self.window)) }
    }
    private func startTracking(until end: Date) {
        guard gps.open(until: end) else { return }
        location.startUpdatingLocation()
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled else { return }
                if self.gps.runOut(now: Date()) { self.stopTracking(); return }
            }
        }
    }
    private func stopTracking() {
        watchdog?.cancel(); watchdog = nil
        guard gps.close() else { return }
        location.stopUpdatingLocation()
    }
    /// A significant move woke the app with GPS off: it starts only if the phone was in a car in the last five minutes.
    private func checkRecentDrive() {
        let now = Date()
        activity.queryActivityStarting(from: now.addingTimeInterval(-ParkingMotionHistory.recentDrive), to: now, to: .main) { [weak self] events, _ in
            let samples = (events ?? []).map { ParkingMotionSample($0) }
            Task { @MainActor [weak self] in
                guard let self, ParkingMotionHistory.droveRecently(samples) else { return }
                self.motion = ParkingMotionHistory.latest(samples)
                self.startTracking(until: Date().addingTimeInterval(Self.window))
            }
        }
    }
    /// Watches a circle around the parked car, so walking back to it, or driving off in it, turns GPS on in time to see
    /// the car leave. The same circle is left alone: registering it again would make iOS forget the phone is inside.
    private func watchCar() {
        let current = location.monitoredRegions.first { $0.identifier == Self.carRegion } as? CLCircularRegion
        var wanted: CLCircularRegion?
        if enabled, location.authorizationStatus == .authorizedAlways, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self),
           let pin = store?.sessions.first(where: { $0.endedAt == nil })?.reliablePin {
            wanted = CLCircularRegion(center: pin.coordinate, radius: 150, identifier: Self.carRegion)
        }
        if let current, let wanted, current.radius == wanted.radius,
           CLLocation(latitude: current.center.latitude, longitude: current.center.longitude)
               .distance(from: CLLocation(latitude: wanted.center.latitude, longitude: wanted.center.longitude)) < 1 { return }
        for region in location.monitoredRegions where region.identifier == Self.carRegion { location.stopMonitoring(for: region) }
        guard let wanted else { return }
        wanted.notifyOnEntry = true
        wanted.notifyOnExit = true
        location.startMonitoring(for: wanted)
    }
    private func stopMonitoring() {
        stopTracking()
        location.stopMonitoringSignificantLocationChanges()
        for region in location.monitoredRegions where region.identifier == Self.carRegion { location.stopMonitoring(for: region) }
        // Even stopping these updates makes iOS ask about Motion & Fitness, so it is only done where they were started.
        if running { activity.stopActivityUpdates() }
        location.allowsBackgroundLocationUpdates = false
        sessionsWatch = nil
        running = false; motion = .unknown; detector = ParkingDetection(); sessionID = nil
    }
    /// Before the account has loaded (a background relaunch) the remembered account stands in; after, they must agree.
    private func accountMatches(_ store: ParkingStore) -> Bool {
        CloudAccount.shared.loaded ? store.scope == CloudAccount.shared.researchHistoryScope
            : store.scope == UserDefaults.standard.string(forKey: Self.lastScopeKey)
    }
    /// Keeps the detector on the current timer and returns that timer, if any.
    @discardableResult private func syncDetector() -> ParkingSession? {
        let active = store?.sessions.first { $0.endedAt == nil }
        if active?.id != sessionID {
            detector = ParkingDetection(); sessionID = active?.id
            detector.parkedAt = active?.reliablePin
        }
        return active
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { resume() }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        detector = ParkingDetection(); sessionID = nil
        message = tr("定位暂不可用，停车计时保留，请手动确认离开。", "Location unavailable. Timer retained; confirm departure manually.", "Lokasi tiada. Pemasa disimpan; sahkan keluar secara manual.")
    }
    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier == Self.carRegion, enabled, let store, accountMatches(store), syncDetector() != nil else { return }
        detector.cameBack(at: Date())
        startTracking(until: Date().addingTimeInterval(Self.window))
    }
    /// iOS reports leaving only after being inside, so the phone was at the car. Walking away needs nothing; driving away
    /// with GPS off (a car parked overnight near home) is the departure the fixes then confirm.
    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier == Self.carRegion, enabled, let store, accountMatches(store), let active = syncDetector(),
              detector.parkedAt != nil else { return }
        let exit = Date(), parkedAt = active.startedAt, id = active.id
        activity.queryActivityStarting(from: exit.addingTimeInterval(-ParkingMotionHistory.leaving), to: exit, to: .main) { [weak self] events, _ in
            let samples = (events ?? []).map { ParkingMotionSample($0) }
            Task { @MainActor [weak self] in
                guard let self, let start = ParkingMotionHistory.droveAway(samples, parkedAt: parkedAt),
                      self.syncDetector()?.id == id, self.detector.parkedAt != nil else { return }
                self.motion = ParkingMotionHistory.latest(samples)
                self.detector.leftInCar(at: exit, drivingSince: start)
                self.startTracking(until: Date().addingTimeInterval(Self.window))
            }
        }
    }
    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {}
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard enabled, let store, accountMatches(store), let fix = locations.last else { return }
        // With GPS off this is a significant-change wake.
        guard gps.on else { checkRecentDrive(); return }
        // Still on the road: GPS stays on for the whole drive, not just the first ten minutes.
        gps.saw(speed: fix.speed, at: fix.timestamp)
        let active = syncDetector()
        // An existing session without a reliable pin must be finished manually.
        if active != nil && detector.parkedAt == nil { return }
        let previous = detector
        guard let event = detector.sample(fix, motion: motion, now: Date()) else { return }
        do {
            switch event {
            case .parked(let pin):
                guard active == nil else { return }
                var session = ParkingSession()
                session.startedAt = pin.timestamp
                session.automaticallyDetected = true
                session.name = tr("自动记录的停车点", "Detected parking spot", "Tempat parkir dikesan")
                session.place = ExpensePlace(name: session.name, latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude,
                                             accuracyMeters: pin.horizontalAccuracy, capturedAt: pin.timestamp)
                // Multiple vehicles cannot be inferred from the phone's location.
                if store.rememberedPlates.count == 1 { session.plate = store.rememberedPlates[0]; session.vehicle = store.vehicle(for: session.plate) }
                try store.save(session); sessionID = session.id
                // Parked: GPS goes off until the phone comes back near the car.
                if location.authorizationStatus == .authorizedAlways { stopTracking() }
            case .departed(let time):
                guard var session = active, time >= session.startedAt else { return }
                session.endedAt = time; session.automaticDeparture = true
                // Inferred duration is not proof of payment. Never debit an account here.
                session.awaitingPaymentReview = session.ledgerIDs.isEmpty
                try store.save(session); store.cancelReminder(session); sessionID = nil
            }
        } catch { detector = previous; message = error.localizedDescription }
    }
}

struct AutomaticParkingLifecycle: ViewModifier {
    @ObservedObject private var account = CloudAccount.shared
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.onChange(of: account.researchHistoryScope, initial: true) { _, scope in AutomaticParking.shared.configure(scope: scope) }
            .onChange(of: phase) { _, next in
                guard next == .active else { return }
                AutomaticParking.shared.configure(scope: account.researchHistoryScope)
                AutomaticParking.shared.resume()
                // A timer detected in the background can only get its Live Activity in the foreground.
                ParkingLiveActivity.refresh()
            }
    }
}

private struct AutomaticParkingSettings: View {
    @ObservedObject private var automation = AutomaticParking.shared
    var body: some View {
        Toggle(isOn: Binding(get: { automation.enabled }, set: { automation.setEnabled($0) })) {
            IslandRowLabel(title: tr("自动记录停车时长", "Automatic parking timer", "Pemasa parkir automatik"), symbol: "timer", color: parkingAccent)
        }
        if automation.enabled {
            if !automation.message.isEmpty { Text(automation.message).font(.footnote).foregroundStyle(.secondary) }
            DisclosureGroup {
                Text(tr("靠定位和运动感应发现你停车。很短的路程或地下停车场可能会漏。只计时，不会扣钱。", "Notices parking from location and motion. Short drives and garages can be missed. It only keeps time; it never takes money.", "Mengesan parkir melalui lokasi dan gerakan. Perjalanan singkat dan garaj mungkin terlepas. Ia hanya mengira masa, tidak menolak wang."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button(tr("允许后台定位", "Allow background location", "Benarkan lokasi latar")) { automation.requestBackgroundPermission() }
                Button(tr("打开系统权限设置", "Open permission settings", "Buka tetapan kebenaran")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } label: {
                IslandRowLabel(title: tr("定位与识别设置", "Detection settings", "Tetapan pengesanan"), symbol: "location.fill", color: IslandPalette.sky)
            }
        }
    }
}

/// The tool's own colour, as its tile wears it.
private let parkingAccent = IslandPalette.mint

extension Ledger {
    func parkingTNGAccountID() throws -> String {
        if let id = automaticBankAccount(source: "TNG", suffix: nil) { return id }
        let wallets = bankAccounts.filter {
            $0.institution == "TNG eWallet" ||
                ($0.institution == nil && ["tng", "tng ewallet"].contains($0.name.lowercased()))
        }
        guard wallets.count == 1 else {
            throw LedgerError.invalid(tr("请在账户中设置一个 TNG eWallet 账户；若有多个，请指定 TNG 自动分配账户。", "Set up a TNG eWallet account. If there are several, configure the TNG automatic account mapping.", "Sediakan akaun TNG eWallet. Jika lebih daripada satu, tetapkan pemetaan akaun automatik TNG."))
        }
        return wallets[0].id
    }
}

struct ParkingVehicle: Codable, Equatable {
    var brand = ""
    var model = ""
    var year = ""
    var color = "silver"
    var body = "hatchback"
    var photo: Data?
    var bodyOverride: String?
    var displayBody: String { bodyOverride ?? VehicleChoices.bodyType(brand: brand, model: model) ?? body }
    var title: String { [brand, model, year].filter { !$0.isEmpty }.joined(separator: " · ") }
    var tint: Color {
        switch color {
        case "white": return .white
        case "black": return Color(white: 0.15)
        case "red": return .red
        case "blue": return .blue
        case "green": return .green
        case "grey": return Color(white: 0.4)
        case "pearl": return Color(red: 0.96, green: 0.94, blue: 0.87)
        case "navy": return Color(red: 0.12, green: 0.2, blue: 0.4)
        case "teal": return .teal
        case "yellow": return .yellow
        case "orange": return .orange
        case "brown": return .brown
        case "beige": return Color(red: 0.8, green: 0.73, blue: 0.6)
        case "gold": return Color(red: 0.77, green: 0.61, blue: 0.3)
        case "purple": return .purple
        case "pink": return .pink
        case "maroon": return Color(red: 0.5, green: 0.1, blue: 0.2)
        case "bronze": return Color(red: 0.6, green: 0.4, blue: 0.25)
        default: return .gray
        }
    }
}

private struct ParkingPaymentReturn: ViewModifier {
    @ObservedObject var store: ParkingStore
    let sessionID: String?
    var enabled = true
    let review: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var asking = false
    private func check() {
        asking = enabled && store.sessions.contains { $0.id == sessionID && $0.endedAt == nil && $0.awaitingPaymentReview == true }
    }
    private func clear() {
        guard var session = store.sessions.first(where: { $0.id == sessionID }) else { return }
        session.awaitingPaymentReview = false
        try? store.save(session)
    }
    func body(content: Content) -> some View {
        content.onAppear { check() }
            .onChange(of: sessionID) { _, _ in check() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { check() } }
            // No button raised it, so it stands in the middle of the screen.
            .alert(tr("已在 TNG 完成付款？", "Did you pay in TNG?", "Sudah bayar dalam TNG?"), isPresented: $asking) {
                Button(tr("已付款，核对资料", "Paid, review details", "Sudah bayar, semak butiran")) { clear(); review() }
                Button(tr("还没付款", "Not paid yet", "Belum bayar"), role: .cancel) { clear() }
            } message: {
                Text(tr("请核对收据金额与到期时间，确认后再记账。", "Check the receipt amount and expiry before recording the expense.", "Semak amaun resit dan masa tamat sebelum merekod belanja."))
            }
    }
}

/// The map represents only a recorded coordinate, never available parking spaces. It fills its card; one finger moves the
/// page, two make the map larger.
private struct ParkingMapCard: View {
    let session: ParkingSession
    var body: some View {
        VStack(spacing: 0) {
            if let place = session.place, let latitude = place.latitude, let longitude = place.longitude {
                let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004))), interactionModes: [.zoom]) {
                    Marker(session.name.isEmpty ? place.name : session.name, systemImage: "parkingsign", coordinate: coordinate).tint(parkingAccent)
                }
                .id("\(latitude),\(longitude)")
                .frame(height: 190)
                .accessibilityLabel(tr("停车位置地图", "Parking location map", "Peta lokasi parkir"))
            }
            if let car = session.vehicle, !car.title.isEmpty {
                HStack(spacing: 12) {
                    IslandIconTile(symbol: "car.side.fill", color: parkingAccent, size: 44).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(car.title).font(.body.weight(.semibold))
                        HStack(spacing: 6) {
                            Circle().fill(car.tint).frame(width: 12, height: 12).overlay(Circle().stroke(Color.gray.opacity(0.5)))
                            Text(VehicleChoices.colourName(car.color)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .listRowInsets(EdgeInsets())
    }
    static func shows(_ session: ParkingSession) -> Bool { session.place?.latitude != nil || session.vehicle?.title.isEmpty == false }
}

/// A parking at a glance, the first card of its page: how long, where, which car, and whether it is paid.
private struct ParkingGlance: View {
    let session: ParkingSession
    private var line: String { [session.plate, session.spotLabel].filter { !$0.isEmpty }.joined(separator: " · ") }
    private var unpaid: Bool { session.paidCents == nil && session.endedAt == nil }
    private var fee: String {
        if let cents = session.paidCents { return tr("已付", "Paid", "Dibayar") + " " + money(cents) }
        return tr("待确认付款", "Payment unconfirmed", "Bayaran belum disahkan")
    }
    var body: some View {
        VStack(spacing: 4) {
            ParkingTimerDial(session: session)
            Text(session.name.isEmpty ? tr("我的车位", "My parking spot", "Tempat kereta saya") : session.name).font(.headline)
            if !line.isEmpty { Text(line).font(.subheadline).foregroundStyle(.secondary) }
            Text(fee).font(.subheadline).monospacedDigit().foregroundStyle(unpaid ? IslandPalette.pumpkin : Color.secondary)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

private struct ParkingTimerDial: View {
    let session: ParkingSession
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let elapsed = max(0, (session.endedAt ?? context.date).timeIntervalSince(session.startedAt))
            let duration = session.paidUntil.map { $0.timeIntervalSince(session.startedAt) } ?? 0
            let fraction = duration > 0 ? min(1, elapsed / duration) : 0
            // Very large words stand under the ring: inside, they would run over it.
            let under: Bool = typeSize.isAccessibilitySize
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(parkingAccent.opacity(0.14), lineWidth: 12)
                    if duration > 0 {
                        Circle().trim(from: 0, to: fraction)
                            .stroke(parkingAccent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: fraction)
                    }
                    if under {
                        sign.font(.system(size: 64, weight: .semibold))
                    } else {
                        VStack(spacing: 6) {
                            sign.font(.title3.weight(.semibold))
                            words(context.date).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        // What the ring leaves free at the height of the time.
                        .frame(width: 156)
                    }
                }
                .frame(width: 200, height: 200)
                if under { VStack(spacing: 6) { words(context.date) } }
            }
            .padding(.vertical, 12).frame(maxWidth: .infinity)
        }
    }
    private var sign: some View {
        Image(systemName: session.endedAt == nil ? "parkingsign" : "checkmark").foregroundStyle(parkingAccent)
    }
    /// How long the car has been there, and how long it may stay.
    @ViewBuilder private func words(_ now: Date) -> some View {
        let minutes = session.durationMinutes(now: now)
        Text(parkingDuration(minutes)).font(.title.bold().monospacedDigit())
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: minutes)
        Text(session.endedAt == nil ? tr("已停时长", "Time parked", "Tempoh parkir") : tr("总停车时长", "Total parking time", "Jumlah tempoh parkir"))
            .font(.caption).foregroundStyle(.secondary)
        if session.endedAt == nil, let end = session.paidUntil {
            let remaining = max(0, Int(ceil(end.timeIntervalSince(now) / 60)))
            Text(remaining > 0 ? tr("剩余", "Remaining", "Baki") + " " + parkingMinutes(remaining) : tr("已到期", "Expired", "Tamat"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(remaining > 0 ? parkingAccent : IslandPalette.pumpkin)
        }
    }
}

struct ParkingReceiptHints {
    var amounts: [String] = []
    var endDates: [Date] = []
    var places: [String] = []
    init(text: String) {
        let lines = text.components(separatedBy: .newlines)
        let money = try! NSRegularExpression(pattern: #"(?i)\b(?:RM|MYR)\s*([0-9]{1,5}\.[0-9]{2})\b"#)
        for match in money.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let range = Range(match.range(at: 1), in: text) {
                let value = String(text[range])
                if !amounts.contains(value) { amounts.append(value) }
            }
        }
        for (index, line) in lines.enumerated() {
            if line.range(of: #"(?i)^\s*(location|car park|parking location|lokasi)\s*:\s*\S"#, options: .regularExpression) != nil,
               let colon = line.firstIndex(of: ":") {
                places.append(String(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).prefix(200)))
            }
            guard line.range(of: #"(?i)(expiry|expires|end time|paid until|tamat|到期|结束时间)"#, options: .regularExpression) != nil else { continue }
            // A time alone is ambiguous; only offer complete date + time candidates.
            let candidates = [line.components(separatedBy: ": ").last ?? line, index + 1 < lines.count ? lines[index + 1] : ""]
            for candidate in candidates {
                guard candidate.range(of: #"\b\d{4}\b"#, options: .regularExpression) != nil,
                      candidate.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) != nil else { continue }
                for format in ["dd/MM/yyyy HH:mm", "dd/MM/yyyy h:mm a", "yyyy-MM-dd HH:mm", "d MMM yyyy h:mm a"] {
                    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
                    formatter.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur"); formatter.dateFormat = format; formatter.isLenient = false
                    if let date = formatter.date(from: candidate.trimmingCharacters(in: .whitespaces)), !endDates.contains(date) { endDates.append(date) }
                }
            }
        }
    }
}

struct ParkingSession: Codable, Identifiable {
    var id = UUID().uuidString
    var startedAt = Date()
    var endedAt: Date?
    var plate = ""
    var vehicle: ParkingVehicle?
    var name = ""
    var bay = ""
    var place: ExpensePlace?
    var photo: Data?
    var paidUntil: Date?
    var paidCents: Int?
    var reminderMinutes = 10
    var expenseID: String?
    var renewalExpenseIDs: [String]?
    var floor: String?
    var zone: String?
    var awaitingPaymentReview: Bool?
    var automaticStreetFee: Bool?
    var automaticallyDetected: Bool?
    var automaticDeparture: Bool?
    var expensePlace: ExpensePlace? {
        guard let place, place.valid, place.belongsToRecordingTime(startedAt),
              place.capturedAt == nil || (place.accuracyMeters.map { $0 <= 50 } ?? false) else { return nil }
        return place
    }
    var expenseMerchant: String {
        // Retain the start-of-parking location for renewals and payments made later.
        if let title = expensePlace?.parkingLocationName { return "Parking Fee · " + title }
        return "Parking Fee"
    }
    func streetFeeCents(at end: Date) -> Int? {
        let seconds = end.timeIntervalSince(startedAt)
        guard seconds.isFinite, seconds >= 0, seconds <= 31 * 86400 else { return nil }
        return max(1, Int(ceil(seconds / 3600))) * 60
    }
    // Stable ID permits retry if the ledger write succeeds but session persistence fails.
    func recordStreetFee(in ledger: inout Ledger, at end: Date) throws -> String? {
        guard automaticStreetFee == true else { return expenseID }
        if !ledgerIDs.isEmpty { return expenseID }
        let id = "parking-fee-" + self.id
        if ledger.expenses.contains(where: { $0.id == id }) { return id }
        guard let cents = paidCents ?? streetFeeCents(at: end), cents > 0 else {
            throw LedgerError.invalid(tr("停车时间或金额无效", "Invalid parking time or amount", "Masa atau amaun parkir tidak sah"))
        }
        // A payment already imported from TNG must not be silently counted again.
        let possiblePayment = ledger.expenses.contains {
            $0.date >= startedAt.addingTimeInterval(-300) && $0.date <= end.addingTimeInterval(300) &&
            ($0.merchant.localizedCaseInsensitiveContains("parking") || (!name.isEmpty && friendKey($0.merchant) == friendKey(name)))
        }
        guard !possiblePayment else {
            throw LedgerError.invalid(tr("已有可能对应的停车账目，请核对后关闭自动入账再结束停车。", "A possible parking entry exists. Review it and disable automatic recording before finishing.", "Rekod parkir mungkin sudah ada. Semak dan matikan rekod automatik sebelum tamat."))
        }
        var entry = Expense(bankAccountID: try ledger.parkingTNGAccountID(), merchant: expenseMerchant, cents: cents, date: startedAt, category: "交通", source: "手动")
        entry.place = expensePlace
        entry.id = id
        entry.note = paidCents == nil
            ? tr("停车助手自动记录：估算费用，RM0.60／小时，不足一小时按一小时；未核实 TNG 实付。", "Automatically recorded estimate: RM0.60 per started hour; TNG payment not verified.", "Anggaran direkod automatik: RM0.60 setiap jam bermula; bayaran TNG belum disahkan.")
            : tr("停车助手自动记录：使用你确认的累计付款金额。", "Automatically recorded using your confirmed total payment.", "Direkod automatik menggunakan jumlah bayaran yang anda sahkan.")
        // TNG is the user's chosen parking account; the amount can still be an estimate.
        guard ledger.screenshotMatches(cents: cents, date: startedAt).isEmpty else {
            throw LedgerError.invalid(tr("已有可能对应的停车账目，请核对后关闭自动入账再结束停车。", "A possible parking entry exists. Review it and disable automatic recording before finishing.", "Rekod parkir mungkin sudah ada. Semak dan matikan rekod automatik sebelum tamat."))
        }
        ledger.expenses.append(entry)
        return id
    }
    var spotLabel: String { [floor ?? "", zone ?? "", bay].filter { !$0.isEmpty }.joined(separator: " · ") }
    var ledgerIDs: [String] { (expenseID.map { [$0] } ?? []) + (renewalExpenseIDs ?? []) }
    func renewalDifference(expenses: [Expense]) -> Int? {
        guard !ledgerIDs.isEmpty, Set(ledgerIDs).count == ledgerIDs.count, let total = paidCents else { return nil }
        let linked = expenses.filter { ledgerIDs.contains($0.id) }
        guard linked.count == ledgerIDs.count else { return nil }
        let difference = total - linked.reduce(0) { $0 + $1.cents }
        return difference > 0 ? difference : nil
    }
    var notificationID: String { "parking." + id }
    func durationMinutes(now: Date) -> Int {
        max(0, Int((endedAt ?? now).timeIntervalSince(startedAt) / 60))
    }
    func reminderDate(now: Date) -> Date? {
        guard endedAt == nil, let paidUntil else { return nil }
        let date = paidUntil.addingTimeInterval(-Double(reminderMinutes * 60))
        return date > now ? date : nil
    }
}

@MainActor
final class ParkingStore: ObservableObject {
    private static var stores: [String: ParkingStore] = [:]
    static func shared(scope: String) -> ParkingStore {
        if let store = stores[scope] { return store }
        let store = ParkingStore(scope: scope); stores[scope] = store; return store
    }
    @Published private(set) var sessions: [ParkingSession] = []
    @Published private(set) var rememberedPlates: [String] = []
    @Published private(set) var vehicles: [String: ParkingVehicle] = [:]
    let scope: String
    private let url: URL
    private let platesKey: String
    var vehiclesURL: URL { url.deletingPathExtension().appendingPathExtension("vehicles.json") }
    static func plateKey(_ raw: String) -> String {
        String(raw.uppercased().filter { !$0.isWhitespace }.prefix(20))
    }
    func vehicle(for plate: String) -> ParkingVehicle? { vehicles[Self.plateKey(plate)] }
    func saveVehicle(_ vehicle: ParkingVehicle, plate: String) throws {
        let key = Self.plateKey(plate)
        guard !key.isEmpty else { throw LedgerError.invalid(tr("请先填写车牌", "Enter a plate first", "Isi plat dahulu")) }
        // Never write over vehicles that couldn't be read.
        if !vehiclesRead { try loadVehicles() }
        var updated = vehicles; updated[key] = vehicle
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: vehiclesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        vehicles = updated
        rememberPlate(plate)
    }
    init(scope: String) {
        self.scope = scope
        let hash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        platesKey = "parking.plates." + hash
        url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Parking").appendingPathComponent(hash + ".json")
    }
    private var vehiclesRead = false
    private func loadVehicles() throws {
        if FileManager.default.fileExists(atPath: vehiclesURL.path) {
            vehicles = try JSONDecoder().decode([String: ParkingVehicle].self, from: Data(contentsOf: vehiclesURL))
            // Files from older versions can't be read while the iPhone is locked, when detection runs.
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                                   ofItemAtPath: vehiclesURL.path)
        }
        vehiclesRead = true
    }
    /// False until load() has read the session file once.
    private(set) var loaded = false
    func load() throws {
        rememberedPlates = UserDefaults.standard.stringArray(forKey: platesKey) ?? []
        // Vehicles are only details of the car: the timer still loads without them.
        try? loadVehicles()
        if FileManager.default.fileExists(atPath: url.path) {
            sessions = try JSONDecoder().decode([ParkingSession].self, from: Data(contentsOf: url))
        }
        loaded = true
        ParkingLiveActivity.sync(sessions, scope: scope)
        if rememberedPlates.isEmpty {
            for session in sessions.reversed() { rememberPlate(session.plate) }
        }
    }
    func save(_ session: ParkingSession) throws {
        if let current = sessions.first(where: { $0.id == session.id }),
           current.automaticDeparture == true, session.endedAt != current.endedAt {
            throw LedgerError.invalid(tr("停车状态已更新，请重新打开记录。", "Parking status changed. Reopen the record.", "Status parkir berubah. Buka semula rekod."))
        }
        if session.endedAt == nil && sessions.contains(where: { $0.id != session.id && $0.endedAt == nil }) {
            throw LedgerError.invalid(tr("已有正在计时的停车记录。", "Another parking timer is active.", "Pemasa parkir lain masih aktif."))
        }
        var updated = sessions.filter { $0.id != session.id }
        updated.insert(session, at: 0)
        try persist(updated)
        rememberPlate(session.plate)
    }
    func rememberPlate(_ raw: String) {
        let plate = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().prefix(20))
        guard !plate.isEmpty else { return }
        rememberedPlates = [plate] + rememberedPlates.filter { $0 != plate }
        UserDefaults.standard.set(rememberedPlates, forKey: platesKey)
    }
    func delete(_ session: ParkingSession) throws {
        try persist(sessions.filter { $0.id != session.id })
        cancelReminder(session)
    }
    func undoAutomaticDeparture(id: String) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id }), sessions[index].automaticDeparture == true,
              !sessions.contains(where: { $0.endedAt == nil }) else { throw LedgerError.invalid("Parking status changed") }
        var updated = sessions
        updated[index].endedAt = nil; updated[index].automaticDeparture = nil
        try persist(updated)
    }
    private func persist(_ updated: [ParkingSession]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Opt-in background detection must be able to save while the screen is locked.
        try JSONEncoder().encode(updated).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        sessions = updated
        ParkingLiveActivity.sync(updated, scope: scope)
    }
    func cancelReminder(_ session: ParkingSession) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [session.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [session.notificationID])
    }
    func remind(_ session: ParkingSession) async throws -> Bool {
        cancelReminder(session)
        guard let date = session.reminderDate(now: Date()) else { return false }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
        guard let current = sessions.first(where: { $0.id == session.id }), current.endedAt == nil,
              current.paidUntil == session.paidUntil, date > Date(),
              CloudAccount.shared.researchHistoryScope == scope else { return false }
        let content = UNMutableNotificationContent()
        content.title = tr("停车即将到期", "Parking expires soon", "Parkir hampir tamat")
        content.body = tr("请查看已确认的停车结束时间，按需续费或取车。", "Check your confirmed parking end time and renew or collect your car.", "Semak masa tamat parkir dan lanjutkan atau ambil kereta.")
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: session.notificationID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)))
        return true
    }
}

extension ParkingStore {
    /// Ends a parking and records its fee, if this one keeps it. The timer's file is written after the ledger, so a
    /// failure in between can be tried again without a second entry.
    func finish(_ session: ParkingSession, in model: LedgerModel) async throws -> ParkingSession {
        var updated = session
        updated.endedAt = Date()
        let finished = updated
        let id = try await model.mutate { ledger in
            try finished.recordStreetFee(in: &ledger, at: finished.endedAt!)
        }
        updated.expenseID = id
        try save(updated)
        cancelReminder(updated)
        Feedback.play(.saved(cents: updated.paidCents))
        return updated
    }
    static func finished(_ session: ParkingSession) -> String {
        session.expenseID == nil ? tr("已结束停车", "Parking ended", "Parkir ditamatkan")
            : tr("已结束停车并保存到账本", "Parking ended and saved to ledger", "Parkir ditamatkan dan disimpan dalam lejar")
    }
}

/// Shows the way on foot to the car, in Maps.
@MainActor private func walkToCar(_ place: ExpensePlace) {
    guard let lat = place.latitude, let lon = place.longitude else { return }
    MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
        .openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
}

private struct ParkingEnding: ViewModifier {
    @Binding var asking: Bool
    let end: () -> Void
    func body(content: Content) -> some View {
        content.confirmationDialog(tr("确认结束停车？", "End this parking session?", "Tamatkan sesi parkir ini?"), isPresented: $asking, titleVisibility: .visible) {
            Button(tr("结束停车", "End parking", "Tamatkan parkir"), action: end)
        } message: {
            Text(tr("停止本机计时和提醒，不会取消或退款 TNG 的停车付款。", "Stops this timer and reminder. It does not cancel or refund parking in TNG.", "Menghentikan pemasa dan peringatan ini. Tidak membatalkan atau memulangkan bayaran TNG."))
        }
    }
}

struct ParkingView: View {
    @ObservedObject private var account = CloudAccount.shared
    var body: some View {
        Group {
            if let scope = account.researchHistoryScope { ParkingHome(scope: scope).id(scope) }
            else { signedOut }
        }.navigationTitle(tr("停车助手", "Parking assistant", "Pembantu parkir")).navigationBarTitleDisplayMode(.inline)
    }
    /// Parking belongs to an account; without one, say why and open sign-in from here.
    private var signedOut: some View {
        IslandEmptyState(title: tr("登录后使用停车助手", "Sign in to use Parking", "Log masuk untuk guna Parkir"),
                         message: tr("记住车停在哪里，并在停车费到期前提醒你。停车记录按账号保存在这部 iPhone。", "Remembers where you parked and reminds you before the parking expires. Records are kept on this iPhone for your account.", "Mengingati tempat anda parkir dan memberi peringatan sebelum masa tamat. Rekod disimpan pada iPhone ini untuk akaun anda.")) {
            NavigationLink { CloudAccountView() } label: { Text(tr("登录", "Sign in", "Log masuk")) }
                .yuejiActionButton()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .yuejiPageSurface()
    }
}

private struct ParkingStatus: View {
    let session: ParkingSession
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 10) {
                Label(session.name.isEmpty ? tr("未填写停车地点", "Parking place not entered", "Tempat parkir belum diisi") : session.name,
                      systemImage: "parkingsign.circle.fill").font(.headline)
                if !session.plate.isEmpty { Text(session.plate).font(.title3.monospaced().bold()) }
                if !session.bay.isEmpty { Label(session.bay, systemImage: "mappin.and.ellipse") }
                let minutes = session.durationMinutes(now: context.date)
                Label(parkingDuration(minutes), systemImage: "timer").font(.title2.monospacedDigit())
                if session.endedAt != nil {
                    Text(tr("已结束", "Ended", "Tamat")).foregroundStyle(.secondary)
                } else if let end = session.paidUntil {
                    if end <= context.date {
                        Label(tr("已确认的停车时间已到期", "Confirmed parking time expired", "Masa parkir disahkan telah tamat"), systemImage: "exclamationmark.clock")
                            .foregroundStyle(IslandPalette.coral)
                    } else {
                        Text(tr("已付费至", "Paid until", "Dibayar sehingga") + " " + end.appFormatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.secondary)
                        Text(end, style: .relative).monospacedDigit()
                    }
                } else {
                    Label(tr("缴费待确认", "Payment awaiting confirmation", "Bayaran menunggu pengesahan"), systemImage: "clock.badge.questionmark")
                        .foregroundStyle(IslandPalette.pumpkin)
                }
                if let cents = session.paidCents { Text(money(cents)).font(.headline) }
            }.padding(.vertical, 8)
        }
    }
}

private struct ParkingHome: View {
    @EnvironmentObject private var model: LedgerModel
    @StateObject private var store: ParkingStore
    @StateObject private var locator = ExpensePlaceLocator()
    @Environment(\.openURL) private var openURL
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var locatedAt: Date?
    @State private var automaticName = ""
    @State private var plate = ""
    @State private var name = ""
    @State private var bay = ""
    @State private var error = ""
    @State private var ready = false
    @State private var startingID: String?
    @State private var goToTNG = false
    @State private var search = ""
    @State private var showingPast = false
    @State private var askingEnd = false
    @State private var endingNow = false
    @State private var notice = ""
    @State private var openedSession: ParkingSession?
    @State private var vehicleEditor: ParkingVehicleEditorRoute?
    private var active: ParkingSession? { store.sessions.first { $0.endedAt == nil } }
    private var previewSession: ParkingSession {
        var value = ParkingSession()
        value.plate = plate; value.name = name; value.bay = bay
        value.vehicle = store.vehicle(for: plate); value.place = locator.result
        return value
    }
    private var savedPlates: [String] {
        store.rememberedPlates
    }
    private var past: [ParkingSession] { store.sessions.filter { $0.endedAt != nil } }
    /// Where this car stood lately, to choose with one tap.
    private var recentPlaces: [String] {
        var names: [String] = []
        for session in past where !session.name.isEmpty && session.name != name && !names.contains(session.name) {
            names.append(session.name)
            if names.count == 4 { break }
        }
        return names
    }
    private var history: [ParkingSession] {
        store.sessions.filter { $0.endedAt != nil && (search.isEmpty ||
            ($0.name + " " + $0.plate + " " + $0.bay).localizedCaseInsensitiveContains(search)) }
    }
    init(scope: String) { _store = StateObject(wrappedValue: ParkingStore.shared(scope: scope)) }
    private func launchTNG() {
        guard var session = active else { return }
        session.awaitingPaymentReview = true
        do { try store.save(session) } catch { self.error = error.localizedDescription; return }
        openURL(URL(string: "https://visit.tngdigital.com.my/StreetParking")!) { accepted in
            if !accepted { error = tr("无法打开 TNG，请手动打开 eWallet 的 Parking。记录已保存。", "Open Parking in TNG manually. Your record is saved.", "Buka Parking dalam TNG sendiri. Rekod telah disimpan.") }
        }
    }
    private func start(tng: Bool) {
        guard ready, startingID == nil, !store.sessions.contains(where: { $0.endedAt == nil }) else { return }
        do {
            var session = ParkingSession()
            session.plate = String(plate.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().prefix(20)); session.name = String(name.prefix(200)); session.bay = String(bay.prefix(200))
            session.vehicle = store.vehicle(for: plate)
            session.automaticStreetFee = tng
            if let locatedAt, Date().timeIntervalSince(locatedAt) < 60 { session.place = locator.result }
            if session.place == nil && session.name == automaticName { session.name = "" }
            try store.save(session)
            startingID = session.id; goToTNG = tng; error = ""; notice = ""
            Feedback.play(.saved(cents: nil))
            if session.place != nil { finishLocation() }
            else { locator.start(automatic: true) }
        } catch { self.error = error.localizedDescription }
    }
    private func finishLocation() {
        guard let id = startingID else { return }
        startingID = nil
        if var session = store.sessions.first(where: { $0.id == id }) {
            session.place = locator.result
            if session.name.isEmpty || session.name == automaticName { session.name = locator.result?.name ?? session.name }
            do { try store.save(session) } catch { self.error = error.localizedDescription }
        }
        if goToTNG { goToTNG = false; launchTNG() }
        else { openedSession = store.sessions.first { $0.id == id } }
    }
    /// The other cars, and what can be changed about this one.
    private var carMenu: some View {
        let key: String = ParkingStore.plateKey(plate)
        return Menu {
            ForEach(savedPlates.filter { ParkingStore.plateKey($0) != key }, id: \.self) { value in
                Button(value, systemImage: "car.side") { plate = value }
            }
            Divider()
            if !key.isEmpty {
                Button(tr("编辑车辆", "Edit vehicle", "Ubah kenderaan"), systemImage: "slider.horizontal.3") {
                    store.rememberPlate(plate)
                    vehicleEditor = ParkingVehicleEditorRoute(plate: plate, vehicle: store.vehicle(for: plate) ?? ParkingVehicle(), adding: false)
                }
            }
            Button(tr("添加车辆", "Add vehicle", "Tambah kenderaan"), systemImage: "plus") { vehicleEditor = ParkingVehicleEditorRoute() }
        } label: {
            Image(systemName: "chevron.up.chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("换车或编辑车辆", "Switch or edit car", "Tukar atau ubah kereta"))
        .accessibilityIdentifier("parking.car")
    }
    private var placeNote: String {
        if locator.busy { return tr("正在查找位置", "Finding your location", "Mencari lokasi anda") }
        if let message = locator.message { return message }
        return locator.result == nil ? tr("可重试定位，也可直接开始", "Retry location or start now", "Cuba lokasi lagi atau mula sekarang")
            : tr("自动定位附近地址，可修改", "Nearby address detected; editable", "Alamat berdekatan dikesan; boleh diubah")
    }
    /// Which car and where: filled in already, and each a field of its own.
    private var arrival: some View {
        Section {
            HStack(spacing: 12) {
                IslandIconTile(symbol: "car.side.fill", color: parkingAccent, size: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    TextField(tr("车牌号码", "Plate number", "Nombor plat"), text: $plate)
                        .font(.body.weight(.semibold)).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .onSubmit { store.rememberPlate(plate) }
                    if let car = store.vehicle(for: plate), !car.title.isEmpty { Text(car.title).font(.footnote).foregroundStyle(.secondary) }
                }.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                carMenu
            }.padding(.vertical, 2)
            HStack(spacing: 12) {
                IslandIconTile(symbol: "mappin.and.ellipse", color: IslandPalette.sky, size: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    TextField(tr("停车场或地区", "Car park or area", "Tempat atau kawasan"), text: $name).font(.body.weight(.semibold))
                    Text(placeNote).font(.footnote).foregroundStyle(.secondary)
                }.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if locator.busy { ProgressView().frame(minWidth: 44, minHeight: 44) } else {
                    Button { name = ""; locator.start(automatic: true) } label: {
                        Image(systemName: "arrow.clockwise").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.borderless).accessibilityLabel(tr("重新定位", "Refresh location", "Segarkan lokasi"))
                }
            }.padding(.vertical, 2)
            let places: [String] = recentPlaces
            if !places.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(places, id: \.self) { place in
                            // A bay can change on every visit; never silently reuse it.
                            Button { FeedbackHaptics.selection(); name = place; bay = "" } label: {
                                Text(place).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                                    .frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(TilePressStyle())
                        }
                    }
                }.scrollClipDisabled().padding(.vertical, -4)
            }
            HStack(spacing: 12) {
                IslandIconTile(symbol: "number", color: IslandPalette.lavender, size: 44).accessibilityHidden(true)
                TextField(tr("楼层 / 区域 / 车位号（可选）", "Floor / zone / bay (optional)", "Tingkat / zon / petak (pilihan)"), text: $bay)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }.padding(.vertical, 2)
        }
    }
    private var startTiles: some View {
        Section {
            QuickActionBar {
                QuickActionButton(title: tr("去 TNG 缴费", "Pay in TNG", "Bayar di TNG"), symbol: "creditcard.fill", tint: IslandPalette.sky, identifier: "parking.pay") { start(tng: true) }
                QuickActionButton(title: tr("只记车位", "Save spot", "Simpan tempat"), symbol: "parkingsign", tint: parkingAccent, identifier: "parking.save") { start(tng: false) }
            }
            .disabled(!ready || startingID != nil)
            .pageRow(top: 3, bottom: 4)
        } footer: {
            Text(tr("路边停车按 RM0.60／小时估算，点结束停车后自动入账；可在详情关闭。", "Street parking is estimated at RM0.60 per started hour and recorded when you finish; disable in details.", "Parkir tepi jalan dianggar RM0.60 setiap jam bermula dan direkod apabila tamat; boleh dimatikan dalam butiran."))
        }
    }
    @ViewBuilder private func standing(_ session: ParkingSession) -> some View {
        Section { ParkingGlance(session: session) }
        Section {
            QuickActionBar {
                if let place = session.place, place.latitude != nil {
                    QuickActionButton(title: tr("找车", "Find car", "Cari kereta"), symbol: "figure.walk", tint: IslandPalette.sky) { walkToCar(place) }
                }
                QuickActionButton(title: tr("缴费 / 续费", "Pay / renew", "Bayar / lanjut"), symbol: "creditcard.fill", tint: IslandPalette.lavender) { launchTNG() }
                QuickActionButton(title: tr("详情", "Details", "Butiran"), symbol: "list.bullet.rectangle.fill", tint: IslandPalette.lagoon, identifier: "parking.details") { openedSession = session }
                QuickActionButton(title: tr("结束停车", "End parking", "Tamatkan parkir"), symbol: "flag.checkered", tint: IslandPalette.coral, identifier: "parking.end") { askingEnd = true }
                    .modifier(ParkingEnding(asking: $askingEnd) { end(session) })
            }
            .disabled(startingID != nil || endingNow)
            .pageRow(top: 3, bottom: 4)
        }
        if ParkingMapCard.shows(session) { Section { ParkingMapCard(session: session) } }
    }
    private func end(_ session: ParkingSession) {
        guard !endingNow else { return }
        endingNow = true; error = ""
        Task { @MainActor in
            defer { endingNow = false }
            do { notice = ParkingStore.finished(try await store.finish(session, in: model)) }
            catch { self.error = error.localizedDescription }
        }
    }
    private func pastRow(_ session: ParkingSession) -> some View {
        NavigationLink { ParkingDetail(store: store, session: session) } label: {
            RecordRow(symbol: "parkingsign", color: parkingAccent, title: session.name.isEmpty ? tr("停车", "Parking", "Parkir") : session.name) {
                Text(session.paidCents.map { money($0) } ?? "—")
            } details: {
                Text([dateLabel(session.startedAt), session.plate].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.disabled(startingID != nil)
    }
    private var homeContent: some View {
        List {
            if !error.isEmpty { Section { Text(error).font(.footnote).foregroundStyle(IslandPalette.coral) } }
            if let session = active { standing(session) } else {
                if !notice.isEmpty { Section { Label(notice, systemImage: "checkmark.circle.fill").labelStyle(.tight).font(.footnote).foregroundStyle(.secondary) } }
                arrival
                startTiles
            }
            if startingID != nil {
                Section {
                    VStack(spacing: 10) {
                        ReadingStack(label: tr("正在保存位置…", "Saving location…", "Menyimpan lokasi…"), size: 64)
                        Button(tr("跳过定位，继续", "Skip location and continue", "Langkau lokasi dan teruskan")) { locator.cancel(); finishLocation() }.yuejiActionButton()
                    }.frame(maxWidth: .infinity)
                }
            }
            Section {
                AutomaticParkingSettings()
                if active == nil, ParkingMapCard.shows(previewSession) {
                    DisclosureGroup { ParkingMapCard(session: previewSession) } label: {
                        IslandRowLabel(title: tr("查看车辆与地图", "Car & map", "Kereta dan peta"), symbol: "map.fill", color: IslandPalette.lagoon)
                    }
                }
                if !past.isEmpty {
                    DisclosureGroup(isExpanded: $showingPast) {
                        if past.count > 8 { TextField(tr("搜索地点、车牌或车位", "Search place, plate or bay", "Cari tempat, plat atau petak"), text: $search) }
                        ForEach(history) { session in pastRow(session) }
                    } label: {
                        IslandRowLabel(title: tr("停车历史", "Parking history", "Sejarah parkir"), symbol: "clock.arrow.circlepath", color: IslandPalette.lavender, value: String(past.count))
                    }
                }
            } footer: {
                Text(tr("停车资料仅保存在此设备；付款后请返回核对。", "Parking details stay on this device. Return after paying to review.", "Butiran parkir kekal pada peranti ini. Kembali selepas bayar untuk semakan."))
            }
        }
        .yuejiListSurface()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: active?.id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: plate)
    }

    var body: some View {
        homeContent
        .modifier(ParkingPaymentReturn(store: store, sessionID: active?.id, enabled: openedSession == nil, review: {
            openedSession = active
        }))
        .sheet(item: $vehicleEditor) { route in
            ParkingVehicleEditor(store: store, plate: route.plate, vehicle: route.vehicle,
                adding: route.adding, onSaved: { plate = $0 })
                .id(route.id)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { openedSession != nil }, set: { if !$0 { openedSession = nil } })) {
            if let session = openedSession { ParkingDetail(store: store, session: session) }
        }
        .task {
            do {
                try store.load(); if plate.isEmpty { plate = savedPlates.first ?? "" }; ready = true
                if active == nil && locator.result == nil && !locator.busy { locator.start(automatic: true) }
            }
            catch { self.error = error.localizedDescription }
        }
        .onChange(of: locator.result) { _, result in
            guard let result else { return }
            locatedAt = Date()
            if name.isEmpty || name == automaticName { name = result.name; automaticName = result.name }
            finishLocation()
        }
        .onChange(of: locator.message) { _, message in if message != nil { finishLocation() } }
        .onDisappear {
            store.rememberPlate(plate)
            locator.cancel(); startingID = nil; goToTNG = false
        }
    }
}

private enum VehicleChoices {
    static func bodyType(brand: String, model: String) -> String? {
        let local: [String: [String: String]] = [
            "Perodua": ["Myvi":"hatchback", "Axia":"hatchback", "Bezza":"sedan", "Ativa":"suv", "Alza":"mpv", "Aruz":"suv", "Viva":"hatchback", "Kancil":"hatchback", "Kelisa":"hatchback", "Kenari":"hatchback", "Kembara":"suv", "Nautica":"suv", "Rusa":"mpv"],
            "Proton": ["Saga":"sedan", "Persona":"sedan", "Iriz":"hatchback", "S70":"sedan", "X50":"suv", "X70":"suv", "X90":"suv", "e.MAS 7":"suv", "Exora":"mpv", "Preve":"sedan", "Suprima S":"hatchback", "Inspira":"sedan", "Waja":"sedan", "Satria":"hatchback", "Putra":"coupe", "Perdana":"sedan", "Gen-2":"hatchback", "Savvy":"hatchback"]
        ]
        if let body = local[brand]?[model] { return body }
        let groups: [(String, String)] = [
            ("pickup", "Hilux|Triton|Navara|D-Max|Ranger|BT-50|F-150|Silverado|Cybertruck|Cannon|Gladiator|R1T|T60|T90|T8|T9"),
            ("mpv", "Alphard|Vellfire|Veloz|Avanza|Innova|Innova Zenix|Hiace|Wish|Estima|Sienta|Odyssey|Freed|Stream|Stepwgn|Serena|Livina|Xpander|Grandis|Ertiga|Biante|Carnival|Staria|Starex|V-Class|Vito|Touran|Sharan|Traveller|M6|D9|009|X9|MIFA 9|G10|G50"),
            ("suv", "HR-V|CR-V|WR-V|BR-V|ZR-V|Corolla Cross|Fortuner|Harrier|RAV4|Land Cruiser|C-HR|bZ4X|X-Trail|Kicks|Juke|Qashqai|Patrol|CX-3|CX-30|CX-5|CX-8|CX-9|CX-60|CX-80|CX-90|ASX|Outlander|Pajero|Pajero Sport|Eclipse Cross|Jimny|Vitara|S-Cross|XV|Crosstrek|Forester|Outback|MU-X|Terios|Rocky|UX|NX|RX|GX|LX|LBX|RZ|X1|X2|X3|X4|X5|X6|X7|iX|iX1|iX3|GLA|GLB|GLC|GLE|GLS|G-Class|EQA|EQB|EQC|Q2|Q3|Q5|Q7|Q8|Tiguan|Touareg|T-Cross|T-Roc|Countryman|XC40|XC60|XC90|EX30|EX90|2008|3008|5008|Koleos|Kona|Tucson|Santa Fe|Palisade|Seltos|Sportage|Sorento|Everest|Model Y|Model X|Atto 3|Sealion 7|Omoda 5|Tiggo 7 Pro|Tiggo 8 Pro|J7|J8|Haval H6|Haval Jolion|Tank 300|Tank 500|Cayenne|Macan|Defender|Discovery|Range Rover|Urus"),
            ("hatchback", "Yaris|Jazz|Fit|Swift|Alto|March|Note|Leaf|Mirage|Mazda2|Polo|Golf|Picanto|Rio|i10|i20|i30|Fiesta|Focus|Dolphin|MG4|Ora Good Cat|Cooper|500|Clio|208|308|C3|C4"),
            ("sedan", "Vios|Camry|Altis|City|Accord|Almera|Sylphy|Sentra|Teana|Attrage|ES|LS|IS|Model 3|Model S|Seal|Ora 07|S60|S90|Passat|Jetta|Arteon|Sonata|Elantra|Cerato|Optima|S70"),
            ("coupe", "86|GR86|Supra|MX-5|BRZ|GT-R|370Z|Z|TT|R8|911|718 Cayman|718 Boxster|Z4|LC|RC|F-Type|Mustang|Camaro|Corvette|Artura|Emira")
        ]
        return groups.first { $0.1.components(separatedBy: "|").contains(model) }?.0
    }
    // Includes older models for existing owners; not an assertion of current sales availability.
    static let brands: [(String, String)] = [
        ("Perodua", "Myvi|Axia|Bezza|Ativa|Alza|Aruz|Viva|Kancil|Kelisa|Kenari|Kembara|Nautica|Rusa"),
        ("Proton", "Saga|Persona|Iriz|S70|X50|X70|X90|e.MAS 7|Exora|Preve|Suprima S|Inspira|Waja|Wira|Iswara|Satria|Putra|Perdana|Gen-2|Savvy"),
        ("Toyota", "Vios|Yaris|Corolla|Corolla Cross|Camry|Altis|Avanza|Veloz|Innova|Innova Zenix|Hilux|Fortuner|Harrier|RAV4|Alphard|Vellfire|Hiace|Land Cruiser|Prius|86|GR86|Supra|C-HR|bZ4X|Wish|Estima|Sienta"),
        ("Honda", "City|City Hatchback|Civic|Accord|HR-V|CR-V|WR-V|BR-V|Jazz|Fit|Freed|Odyssey|Stream|Stepwgn|Insight|e|ZR-V"),
        ("Nissan", "Almera|Sylphy|Sentra|Teana|Latio|Livina|Serena|X-Trail|Kicks|Navara|Leaf|March|Note|Juke|Qashqai|Patrol|GT-R|370Z|Z"),
        ("Mazda", "2|3|6|CX-3|CX-30|CX-5|CX-8|CX-9|CX-60|CX-80|CX-90|MX-5|BT-50|Biante"),
        ("Mitsubishi", "Xpander|Triton|ASX|Outlander|Pajero|Pajero Sport|Lancer|Attrage|Mirage|Grandis|Eclipse Cross"),
        ("Suzuki", "Swift|Jimny|Vitara|S-Cross|Ertiga|Alto|Baleno|Ciaz|Ignis|SX4|Kizashi"),
        ("Subaru", "XV|Crosstrek|Forester|Outback|Impreza|WRX|BRZ|Legacy|Levorg|Solterra"),
        ("Isuzu", "D-Max|MU-X|Trooper"),
        ("Daihatsu", "Mira|Move|Tanto|Terios|Rocky|Sirion|Copen|Gran Max|Xenia|Ayla"),
        ("Lexus", "IS|ES|LS|UX|NX|RX|GX|LX|LBX|LM|LC|RC|RZ|CT"),
        ("BMW", "1 Series|2 Series|3 Series|4 Series|5 Series|6 Series|7 Series|8 Series|X1|X2|X3|X4|X5|X6|X7|i3|i4|i5|i7|iX|iX1|iX3|Z4|M2|M3|M4|M5"),
        ("Mercedes-Benz", "A-Class|B-Class|C-Class|E-Class|S-Class|CLA|CLS|GLA|GLB|GLC|GLE|GLS|G-Class|EQA|EQB|EQC|EQE|EQS|V-Class|Vito|SL|SLC|AMG GT"),
        ("Audi", "A1|A3|A4|A5|A6|A7|A8|Q2|Q3|Q5|Q7|Q8|Q4 e-tron|Q8 e-tron|e-tron GT|TT|R8"),
        ("Volkswagen", "Polo|Golf|Jetta|Passat|Arteon|Tiguan|Touareg|T-Cross|T-Roc|Touran|Sharan|Vento|Beetle|ID.3|ID.4|ID.5|ID.7|ID. Buzz"),
        ("MINI", "Cooper|Clubman|Countryman|Aceman"),
        ("Volvo", "S60|S90|V40|V60|V90|XC40|XC60|XC90|C40|EX30|EX90"),
        ("Peugeot", "208|2008|308|3008|408|5008|508|RCZ|Traveller"),
        ("Renault", "Clio|Captur|Megane|Fluence|Koleos|Kadjar|Scenic|Zoe"),
        ("Citroen", "C3|C4|C5|C3 Aircross|C5 Aircross|Berlingo|Grand C4 Picasso"),
        ("Skoda", "Fabia|Octavia|Superb|Kamiq|Karoq|Kodiaq|Enyaq"),
        ("Hyundai", "i10|i20|i30|Accent|Elantra|Sonata|Kona|Tucson|Santa Fe|Palisade|Staria|Starex|Ioniq|Ioniq 5|Ioniq 6"),
        ("Kia", "Picanto|Rio|Cerato|Forte|K3|K5|Optima|Seltos|Sportage|Sorento|Carnival|Niro|Stinger|EV3|EV6|EV9"),
        ("Ford", "Fiesta|Focus|Mondeo|Mustang|Ranger|Everest|Escape|Kuga|Explorer|F-150|Bronco|Transit"),
        ("Chevrolet", "Spark|Aveo|Sonic|Cruze|Malibu|Captiva|Trax|Trailblazer|Equinox|Tahoe|Suburban|Silverado|Camaro|Corvette"),
        ("Tesla", "Model 3|Model Y|Model S|Model X|Cybertruck"),
        ("BYD", "Atto 3|Dolphin|Seal|Sealion 7|M6|Atto 2|Han|Tang|Song Plus|Yuan Plus|Qin Plus"),
        ("Chery", "Omoda 5|Tiggo 7 Pro|Tiggo 8 Pro|Tiggo 4 Pro|Arrizo 5|Arrizo 8"),
        ("Omoda", "C5|E5|C9"), ("Jaecoo", "J7|J8"),
        ("GWM", "Haval H6|Haval Jolion|Ora Good Cat|Ora 07|Tank 300|Tank 500|Cannon"),
        ("Geely", "Coolray|Boyue|Boyue L|Monjaro|Emgrand|Okavango|Geometry C"),
        ("MG", "MG3|MG4|MG5|ZS|HS|Cyberster"),
        ("GAC", "GS3 Emzoom|GS8|M8|Aion Y Plus|Aion ES"),
        ("XPeng", "G6|G9|P7|X9"), ("Zeekr", "001|007|009|X"),
        ("Nio", "ET5|ET7|ES6|ES8|EC6"), ("Leapmotor", "T03|C10|C11|C16"),
        ("smart", "fortwo|forfour|#1|#3|#5"),
        ("Porsche", "911|718 Cayman|718 Boxster|Cayenne|Macan|Panamera|Taycan"),
        ("Land Rover", "Defender|Discovery|Discovery Sport|Range Rover|Range Rover Sport|Range Rover Evoque|Range Rover Velar"),
        ("Jaguar", "XE|XF|XJ|F-Type|F-Pace|E-Pace|I-Pace"),
        ("Jeep", "Wrangler|Grand Cherokee|Cherokee|Compass|Renegade|Gladiator"),
        ("Fiat", "500|Panda|Tipo|Punto|124 Spider"),
        ("Alfa Romeo", "Giulia|Stelvio|Tonale|Giulietta|159|4C"),
        ("Ferrari", "Roma|Portofino|296|SF90|812|F8|488|458|Purosangue"),
        ("Lamborghini", "Huracan|Aventador|Urus|Revuelto|Gallardo"),
        ("Maserati", "Ghibli|Quattroporte|Levante|Grecale|GranTurismo|MC20"),
        ("Bentley", "Continental GT|Flying Spur|Bentayga|Mulsanne"),
        ("Rolls-Royce", "Ghost|Phantom|Cullinan|Wraith|Dawn|Spectre"),
        ("Aston Martin", "DB9|DB11|DB12|Vantage|DBX|DBS"),
        ("McLaren", "570S|600LT|720S|750S|GT|Artura"),
        ("Lotus", "Elise|Exige|Evora|Emira|Eletre|Emeya"),
        ("Infiniti", "Q50|Q60|Q70|QX50|QX60|QX80"),
        ("Acura", "Integra|TLX|RDX|MDX|NSX"), ("Genesis", "G70|G80|G90|GV60|GV70|GV80"),
        ("Polestar", "1|2|3|4"), ("Saab", "9-3|9-5|900|9000"),
        ("SEAT", "Ibiza|Leon|Arona|Ateca|Tarraco"), ("Cupra", "Born|Formentor|Leon|Ateca|Tavascan"),
        ("Dacia", "Sandero|Duster|Logan|Jogger|Spring"),
        ("Tata", "Tiago|Tigor|Nexon|Harrier|Safari|Punch"),
        ("Mahindra", "Scorpio|XUV700|Thar|Bolero|XUV300"),
        ("Changan", "Alsvin|CS35 Plus|CS55 Plus|CS75 Plus|UNI-T|UNI-K"),
        ("Wuling", "Hongguang|Hongguang Mini EV|Air EV|Bingo|Almaz"),
        ("Maxus", "G10|G50|MIFA 9|T60|T90"), ("JAC", "T8|T9|JS4|JS6"),
        ("BAIC", "X55|BJ40|BJ80"), ("Chrysler", "300|Pacifica|Voyager"),
        ("Dodge", "Charger|Challenger|Durango|Journey"), ("Ram", "1500|2500|3500"),
        ("GMC", "Sierra|Yukon|Acadia|Terrain|Hummer EV"),
        ("Cadillac", "CT4|CT5|XT4|XT5|XT6|Escalade|Lyriq"),
        ("Lincoln", "Navigator|Aviator|Corsair|Nautilus"),
        ("Buick", "Encore|Envision|Enclave|LaCrosse"),
        ("Rivian", "R1T|R1S"), ("Lucid", "Air|Gravity"),
        ("VinFast", "VF 3|VF 5|VF 6|VF 7|VF 8|VF 9"),
        ("Denza", "D9|N7|Z9"), ("Hongqi", "H5|H9|HS5|HS7|E-HS9")
    ]
    static func models(_ brand: String) -> [String] {
        brands.first { $0.0 == brand }?.1.components(separatedBy: "|") ?? []
    }
    static let colours = ["silver", "grey", "white", "pearl", "black", "red", "maroon", "blue", "navy", "teal", "green", "yellow", "orange", "brown", "beige", "gold", "bronze", "purple", "pink"]
    static func colourName(_ id: String) -> String {
        switch id {
        case "silver": return tr("银色", "Silver", "Perak")
        case "grey": return tr("灰色", "Grey", "Kelabu")
        case "white": return tr("白色", "White", "Putih")
        case "pearl": return tr("珍珠白", "Pearl white", "Putih mutiara")
        case "black": return tr("黑色", "Black", "Hitam")
        case "red": return tr("红色", "Red", "Merah")
        case "maroon": return tr("酒红色", "Maroon", "Merah hati")
        case "blue": return tr("蓝色", "Blue", "Biru")
        case "navy": return tr("深蓝色", "Navy", "Biru tua")
        case "teal": return tr("蓝绿色", "Teal", "Biru kehijauan")
        case "green": return tr("绿色", "Green", "Hijau")
        case "yellow": return tr("黄色", "Yellow", "Kuning")
        case "orange": return tr("橙色", "Orange", "Jingga")
        case "brown": return tr("棕色", "Brown", "Coklat")
        case "beige": return tr("米色", "Beige", "Beige")
        case "gold": return tr("金色", "Gold", "Emas")
        case "bronze": return tr("铜色", "Bronze", "Gangsa")
        case "purple": return tr("紫色", "Purple", "Ungu")
        case "pink": return tr("粉红色", "Pink", "Merah jambu")
        default: return id
        }
    }
}

struct VehicleChoiceList: View {
    let title: String
    let choices: [String]
    @Binding var selection: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    private var matches: [String] {
        let all = selection.isEmpty || choices.contains(selection) ? choices : [selection] + choices
        return search.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        List {
            ForEach(matches, id: \.self) { value in
                Button {
                    selection = value
                    dismiss()
                } label: {
                    HStack {
                        Text(value).foregroundStyle(.primary)
                        Spacer()
                        if selection == value { Image(systemName: "checkmark").foregroundStyle(IslandTheme.accent) }
                    }.rowInk()
                }
            }
            if matches.isEmpty {
                IslandEmptyState(title: tr("没有匹配车型", "No match", "Tiada padanan"), message: tr("请尝试其他名称。", "Try another name.", "Cuba nama lain."))
                    .listRowBackground(Color.clear)
            }
        }
        .yuejiListSurface().navigationTitle(title)
        .searchable(text: $search)
    }
}

struct ParkingVehicleEditorRoute: Identifiable {
    let id = UUID()
    var plate = ""
    var vehicle = ParkingVehicle()
    var adding = true
}

struct ParkingVehicleEditor: View {
    @ObservedObject var store: ParkingStore
    let plate: String
    @State var vehicle: ParkingVehicle
    var adding = false
    var onSaved: (String) -> Void = { _ in }
    @State private var newPlate = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.yuejiReduceMotion) private var reduceMotion
    @State private var error = ""
    /// The paint itself instead of its name in a list.
    private var paints: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 0)], spacing: 0) {
            ForEach(VehicleChoices.colours, id: \.self) { colour in
                let chosen: Bool = colour == vehicle.color
                Button { vehicle.color = colour } label: {
                    Circle().fill(ParkingVehicle(color: colour).tint).frame(width: 28, height: 28)
                        .overlay { Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) }
                        .padding(5)
                        .overlay { Circle().strokeBorder(IslandTheme.accent, lineWidth: 2.5).opacity(chosen ? 1 : 0) }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(VehicleChoices.colourName(colour)).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .buttonStyle(TilePressStyle())
        .animation(reduceMotion ? nil : YueJiMotion.press, value: vehicle.color)
        .yuejiHaptic(.selection, trigger: vehicle.color)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if adding {
                        TextField(tr("车牌号码", "Plate number", "Nombor plat"), text: $newPlate)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    } else {
                        LabeledContent(tr("车牌", "Plate", "Plat"), value: plate)
                    }
                    NavigationLink {
                        VehicleChoiceList(title: tr("选择品牌", "Choose brand", "Pilih jenama"), choices: VehicleChoices.brands.map { $0.0 },
                            selection: Binding(get: { vehicle.brand }, set: {
                                if vehicle.brand != $0 { vehicle.brand = $0; vehicle.model = ""; vehicle.bodyOverride = nil }
                            }))
                    } label: {
                        LabeledContent(tr("品牌", "Brand", "Jenama"), value: vehicle.brand.isEmpty ? tr("请选择", "Choose", "Pilih") : vehicle.brand)
                    }
                    NavigationLink {
                        VehicleChoiceList(title: tr("选择车型", "Choose model", "Pilih model"), choices: VehicleChoices.models(vehicle.brand),
                            selection: Binding(get: { vehicle.model }, set: { vehicle.model = $0; vehicle.bodyOverride = nil }))
                    } label: {
                        LabeledContent(tr("车型", "Model", "Model"), value: vehicle.model.isEmpty ? tr("请选择", "Choose", "Pilih") : vehicle.model)
                    }.disabled(vehicle.brand.isEmpty)
                    Picker(tr("年份（可选）", "Year (optional)", "Tahun (pilihan)"), selection: $vehicle.year) {
                        Text(tr("未选择", "Not selected", "Belum dipilih")).tag("")
                        if !vehicle.year.isEmpty, !(1950...Calendar.app.component(.year, from: Date())).contains(Int(vehicle.year) ?? 0) {
                            Text(vehicle.year).tag(vehicle.year)
                        }
                        ForEach((1950...Calendar.app.component(.year, from: Date())).reversed(), id: \.self) { year in
                            Text(String(year)).tag(String(year))
                        }
                    }
                    Picker(tr("车身类型", "Body type", "Jenis badan"), selection: Binding(get: { vehicle.displayBody }, set: { vehicle.body = $0; vehicle.bodyOverride = $0 })) {
                        Text(tr("通用车型（旧设置）", "Generic (legacy)", "Umum (lama)")).tag("car")
                        Text(tr("掀背车", "Hatchback", "Hatchback")).tag("hatchback")
                        Text(tr("三厢轿车", "Sedan", "Sedan")).tag("sedan")
                        Text("SUV").tag("suv")
                        Text("MPV").tag("mpv")
                        Text(tr("皮卡", "Pickup", "Pikap")).tag("pickup")
                        Text(tr("跑车 / 双门轿跑", "Sports / coupe", "Sport / coupe")).tag("coupe")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if !error.isEmpty { Text(error).foregroundStyle(IslandPalette.coral) }
                        Text(tr("常见车型会自动匹配；不同年份或版本有差异时，可在这里调整车身类型。", "Common models match automatically. Adjust the body style here for a different year or variant.", "Model biasa dipadankan automatik. Laraskan jenis badan untuk tahun atau varian berbeza."))
                    }
                }
                Section {
                    paints
                } header: {
                    HStack {
                        Text(tr("车身颜色", "Vehicle colour", "Warna kenderaan"))
                        Spacer()
                        Text(VehicleChoices.colourName(vehicle.color)).fontWeight(.regular).accessibilityHidden(true)
                    }
                }
            }
            .yuejiListSurface().navigationTitle(tr("我的车辆", "My vehicle", "Kenderaan saya"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消", "Cancel", "Batal"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存", "Save", "Simpan"), systemImage: "checkmark") {
                        let savedPlate = adding ? ParkingStore.plateKey(newPlate) : plate
                        guard !ParkingStore.plateKey(savedPlate).isEmpty else { return }
                        if adding && (store.vehicle(for: savedPlate) != nil || store.rememberedPlates.contains(where: { ParkingStore.plateKey($0) == savedPlate })) {
                            error = tr("此车牌已存在，请通过换车选择。", "This plate already exists. Select it with Switch.", "Plat ini sudah ada. Pilih melalui Tukar.")
                            return
                        }
                        vehicle.brand = String(vehicle.brand.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                        vehicle.model = String(vehicle.model.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                        vehicle.year = String(vehicle.year.filter(\.isNumber).prefix(4))
                        do { try store.saveVehicle(vehicle, plate: savedPlate); onSaved(savedPlate); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }.disabled(adding && ParkingStore.plateKey(newPlate).isEmpty)
                }
            }

        }
    }
}

private func parkingMinutes(_ minutes: Int) -> String {
    tr("\(minutes) 分钟", LocalizedPhrase("\(minutes) min"), "\(minutes) min")
}
/// Time parked, such as "1 h 20 min".
private func parkingDuration(_ total: Int) -> String {
    let hours: Int = total / 60
    let rest: Int = total % 60
    return tr("\(hours) 小时 \(rest) 分钟", LocalizedPhrase("\(hours) h \(rest) min"), "\(hours) j \(rest) min")
}

struct ParkingDetail: View {
    @ObservedObject var store: ParkingStore
    @EnvironmentObject private var model: LedgerModel
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State var session: ParkingSession
    @State private var until = Date().addingTimeInterval(3600)
    @State private var amount = ""
    @State private var message = ""
    @State private var photo: PhotosPickerItem?
    @State private var receipt: PhotosPickerItem?
    @State private var receiptText = ""
    @State private var busy = false
    @State private var deleting = false
    @State private var ending = false
    @State private var initialized = false
    @State private var expenseDraft: Expense?
    @State private var editingExpense = false
    private var linkedExpenses: [Expense] { model.ledger.expenses.filter { session.ledgerIDs.contains($0.id) } }
    private func launchTNG() {
        session.awaitingPaymentReview = true
        do { try store.save(session) } catch { message = error.localizedDescription; return }
        openURL(URL(string: "https://visit.tngdigital.com.my/StreetParking")!)
    }
    private func prepareRenewal() {
        guard let difference = session.renewalDifference(expenses: model.ledger.expenses) else {
            message = tr("累计费用没有增加，请核对已有账目。", "The total has not increased. Review existing entries.", "Jumlah tidak meningkat. Semak rekod sedia ada."); return
        }
        editingExpense = false
        let accountID: String
        do { accountID = try model.ledger.parkingTNGAccountID() }
        catch { message = error.localizedDescription; return }
        var draft = Expense(bankAccountID: accountID, merchant: session.expenseMerchant, cents: difference, date: Date(), category: "交通", source: "手动")
        draft.place = session.expensePlace
        draft.note = tr("停车续费差额；请核对本次付款金额和时间。", "Parking renewal difference; verify this payment amount and time.", "Perbezaan lanjutan parkir; semak amaun dan masa bayaran ini.")
        expenseDraft = draft
    }
    private func save() { do { try store.save(session); message = tr("已保存", "Saved", "Disimpan") } catch { message = error.localizedDescription } }
    private func confirmPayment() {
        guard until > Date(), until > session.startedAt else { message = tr("请选择未来的结束时间", "Choose a future end time", "Pilih masa tamat akan datang"); return }
        do {
            let cents: Int? = amount.isEmpty ? nil : try toCents(amount)
            if let cents, cents <= 0 { throw LedgerError.invalid(tr("金额必须大于零", "Amount must be positive", "Amaun mesti positif")) }
            var updated = session; updated.paidUntil = until; updated.paidCents = cents; updated.awaitingPaymentReview = false
            try store.save(updated); session = updated; busy = true
            Task { @MainActor in
                defer { busy = false }
                do {
                    let scheduled = try await store.remind(updated)
                    message = scheduled ? tr("已确认，提醒已安排", "Confirmed; reminder scheduled", "Disahkan; peringatan dijadualkan") : tr("已确认，但未安排提醒：检查通知权限或提前时间。", "Confirmed, but no reminder scheduled. Check permission and lead time.", "Disahkan tetapi tiada peringatan. Semak kebenaran dan masa awal.")
                } catch { message = tr("已确认，但提醒设置失败。", "Confirmed, but reminder setup failed.", "Disahkan tetapi peringatan gagal.") }
            }
        } catch { message = error.localizedDescription }
    }
    private func prepareExpense() {
        guard let cents = session.paidCents, session.expenseID == nil else { return }
        let accountID: String
        do { accountID = try model.ledger.parkingTNGAccountID() }
        catch { message = error.localizedDescription; return }
        var draft = Expense(bankAccountID: accountID, merchant: session.expenseMerchant, cents: cents, date: session.startedAt, category: "交通", source: "手动")
        draft.place = session.expensePlace
        draft.note = tr("停车费用；请核对付款时间、账户和已有记录。", "Parking fee; verify payment time, account and existing entries.", "Bayaran parkir; semak masa, akaun dan rekod sedia ada.")
        // Use the existing screenshot duplicate-review flow; no ledger entry is created here.
        editingExpense = false
        expenseDraft = draft
    }
    private func finishParking() {
        guard !busy else { return }
        busy = true
        let current = session
        Task { @MainActor in
            defer { busy = false }
            do {
                session = try await store.finish(current, in: model)
                message = ParkingStore.finished(session)
            } catch { message = error.localizedDescription }
        }
    }
    /// What the TNG receipt says, typed or read from its picture, and when to be reminded.
    private var payment: some View {
        Section {
            PhotosPicker(selection: $receipt, matching: .images) {
                IslandRowLabel(title: tr("识别付款截图（本机）", "Read payment screenshot (on device)", "Baca tangkap layar bayaran (pada peranti)"), symbol: "text.viewfinder", color: IslandPalette.sky)
            }.disabled(busy)
            if !receiptText.isEmpty {
                DisclosureGroup(tr("识别文字 · 请核对", "Recognized text · review", "Teks dikenal pasti · semak")) { Text(receiptText).font(.caption).textSelection(.enabled) }
                let hints = ParkingReceiptHints(text: receiptText)
                ForEach(hints.amounts, id: \.self) { value in
                    Button("MYR " + value) { amount = value }
                }
                ForEach(hints.endDates, id: \.self) { date in
                    Button { until = date } label: { Text(dateLabel(date, time: true)) }
                }
                ForEach(Array(Set(hints.places)).sorted(), id: \.self) { place in
                    Button(place) { session.name = place }
                }
                Text(tr("点选候选资料填入表单，不会自动确认付款。", "Tap a candidate to fill the form; this does not confirm payment.", "Tekan cadangan untuk mengisi borang; bayaran tidak disahkan automatik."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            DatePicker(tr("已付费至", "Paid until", "Sah hingga"), selection: $until)
            TextField(tr("累计付款金额 MYR（可选）", "Total paid MYR (optional)", "Jumlah dibayar MYR (pilihan)"), text: $amount).keyboardType(.decimalPad)
            Picker(tr("提前提醒", "Remind before", "Ingatkan sebelum"), selection: $session.reminderMinutes) {
                ForEach([5, 10, 15], id: \.self) { Text(parkingMinutes($0)).tag($0) }
            }
            Button(tr("确认已付款并设置提醒", "Confirm payment and set reminder", "Sahkan bayaran dan tetapkan peringatan"), action: confirmPayment)
                .buttonStyle(LedgerPrimaryActionStyle()).disabled(busy)
        } header: {
            Text(tr("缴费与提醒", "Payment and reminder", "Bayaran dan peringatan"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !message.isEmpty { Text(message) }
                Text(tr("跳转不会确认付款。请按 TNG 收据核对以下资料。", "Opening TNG does not confirm payment. Check these fields against your receipt.", "Membuka TNG tidak mengesahkan bayaran. Semak medan dengan resit."))
                if session.paidCents != nil {
                    Text(tr("续费后填写累计金额和新到期时间，再在下方更新原账目或记录续费差额。", "After renewal, enter the cumulative total and new expiry, then update an existing entry or record the difference below.", "Selepas lanjutan, isi jumlah terkumpul dan tamat baharu, kemudian kemas kini rekod atau rekod perbezaan di bawah."))
                }
            }
        }
    }
    var body: some View {
        Form {
            Section {
                ParkingGlance(session: session)
                if session.automaticallyDetected == true || session.automaticDeparture == true {
                    Label(tr("定位与运动识别 · 时间为估算", "Location and motion · estimated times", "Lokasi dan gerakan · anggaran masa"), systemImage: "location.circle").labelStyle(.tight)
                        .font(.footnote).foregroundStyle(.secondary)
                    if session.automaticDeparture == true {
                        ActionRow(title: tr("还没离开，继续计时", "Still parked — resume timer", "Masih parkir — sambung pemasa"), symbol: "timer", color: IslandPalette.lagoon) {
                            do {
                                try store.undoAutomaticDeparture(id: session.id)
                                if let updated = store.sessions.first(where: { $0.id == session.id }) { session = updated }
                            } catch { message = error.localizedDescription }
                        }
                    }
                }
            }
            if session.endedAt == nil {
                Section {
                    QuickActionBar {
                        if let place = session.place, place.latitude != nil {
                            QuickActionButton(title: tr("找车", "Find car", "Cari kereta"), symbol: "figure.walk", tint: IslandPalette.sky) { walkToCar(place) }
                        }
                        QuickActionButton(title: tr("缴费 / 续费", "Pay / renew", "Bayar / lanjut"), symbol: "creditcard.fill", tint: IslandPalette.lavender) { launchTNG() }
                        QuickActionButton(title: tr("结束停车", "End parking", "Tamatkan parkir"), symbol: "flag.checkered", tint: IslandPalette.coral, identifier: "parking.end") { ending = true }
                            .modifier(ParkingEnding(asking: $ending) { finishParking() })
                    }
                    .disabled(busy)
                    .pageRow(top: 3, bottom: 4)
                } footer: { if !message.isEmpty { Text(message) } }
            }
            if ParkingMapCard.shows(session) { Section { ParkingMapCard(session: session) } }
            Section {
                LabeledContent(tr("开始时间", "Start time", "Masa mula"), value: dateLabel(session.startedAt, time: true))
                if let end = session.endedAt { LabeledContent(tr("已结束", "Ended", "Tamat"), value: dateLabel(end, time: true)) }
                if let end = session.paidUntil { LabeledContent(tr("已确认的结束时间", "Confirmed end time", "Masa tamat disahkan"), value: dateLabel(end, time: true)) }
                if session.endedAt == nil {
                    Toggle(tr("路边停车 · 结束时自动入账", "Street parking · Record on finish", "Parkir tepi jalan · Rekod apabila tamat"), isOn: Binding(get: { session.automaticStreetFee == true }, set: { session.automaticStreetFee = $0; save() }))
                }
            } footer: {
                if session.endedAt == nil, session.automaticStreetFee == true {
                    Text(tr("RM0.60／小时，不足一小时按一小时。优先使用已确认付款金额，否则记为估算；未与 TNG 同步。", "RM0.60 per started hour. Uses confirmed payment when available, otherwise records an estimate; not synced with TNG.", "RM0.60 setiap jam bermula. Guna bayaran disahkan atau rekod anggaran; tidak disegerak dengan TNG."))
                } else if session.paidUntil != nil {
                    Text(tr("缴费由你确认，未与 TNG 同步", "Payment confirmed by you; not synced with TNG", "Bayaran disahkan oleh anda; tidak disegerak dengan TNG"))
                }
            }
            if session.endedAt == nil { payment }
            Section {
                DisclosureGroup {
                    TextField(tr("车牌", "Plate", "Plat"), text: $session.plate)
                    TextField(tr("停车场或地区", "Car park or area", "Tempat atau kawasan"), text: $session.name)
                    TextField(tr("楼层", "Floor", "Tingkat"), text: Binding(get: { session.floor ?? "" }, set: { session.floor = String($0.prefix(40)) }))
                    TextField(tr("区域", "Zone", "Zon"), text: Binding(get: { session.zone ?? "" }, set: { session.zone = String($0.prefix(60)) }))
                    TextField(tr("车位号 / 原车位备注", "Bay / previous spot notes", "Petak / nota tempat lama"), text: $session.bay)
                    PhotosPicker(selection: $photo, matching: .images) { IslandRowLabel(title: tr("添加车位照片", "Add parking photo", "Tambah foto parkir"), symbol: "photo.fill", color: IslandPalette.sky) }.disabled(busy)
                    if let data = session.photo, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        Button(tr("移除照片", "Remove photo", "Buang foto"), role: .destructive) { session.photo = nil; save() }
                    }
                    Text(tr("定位无法判断楼层；请补充车位号或照片。", "GPS cannot identify the floor. Add a bay number or photo.", "GPS tidak mengenal pasti tingkat. Tambah nombor petak atau foto."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(tr("保存车位资料", "Save parking details", "Simpan butiran parkir"), action: save)
                        .buttonStyle(LedgerPrimaryActionStyle())
                } label: {
                    IslandRowLabel(title: tr("车位备注与照片", "Spot notes & photo", "Nota petak dan foto"), symbol: "square.and.pencil", color: IslandPalette.lavender)
                }
            }
            if session.endedAt != nil {
                Section(tr("补录停车费用", "Add final parking fee", "Tambah bayaran akhir parkir")) {
                    TextField(tr("累计付款金额 MYR", "Total paid MYR", "Jumlah dibayar MYR"), text: $amount).keyboardType(.decimalPad)
                    Button(tr("保存费用", "Save fee", "Simpan bayaran")) {
                        do {
                            let cents = try toCents(amount)
                            guard cents > 0 else { throw LedgerError.invalid(tr("金额必须大于零", "Amount must be positive", "Amaun mesti positif")) }
                            var updated = session; updated.paidCents = cents
                            try store.save(updated); session = updated
                        } catch { message = error.localizedDescription }
                    }
                        .buttonStyle(LedgerPrimaryActionStyle())
                }
            }
            Section {
                if let id = session.expenseID {
                    Text(model.ledger.expenses.contains(where: { $0.id == id }) ? tr("已保存到账本", "Saved to ledger", "Disimpan dalam lejar") : tr("曾保存到账本，原记录已不在当前账本中。", "Previously saved; the entry is no longer in this ledger.", "Pernah disimpan; rekod tiada lagi dalam lejar ini."))
                    ForEach(linkedExpenses) { entry in
                        Button { editingExpense = true; expenseDraft = entry } label: {
                            IslandRowLabel(title: tr("查看 / 修改停车账目", "Review / edit parking expense", "Semak / ubah belanja parkir"), symbol: "square.and.pencil", color: IslandPalette.lavender, value: money(entry.cents))
                        }
                    }
                    if linkedExpenses.count == session.ledgerIDs.count {
                        ActionRow(title: tr("新增续费差额", "Record renewal difference", "Rekod perbezaan lanjutan"), symbol: "plus", color: IslandPalette.mint, action: prepareRenewal)
                    }
                } else if session.paidCents != nil {
                    Button(tr("核对并记账", "Review and record expense", "Semak dan rekod belanja"), action: prepareExpense)
                        .buttonStyle(LedgerPrimaryActionStyle())
                }
                Button(tr("删除停车记录", "Delete parking record", "Padam rekod parkir"), role: .destructive) { deleting = true }.disabled(busy)
                if busy { ProgressView() }
                if !message.isEmpty, session.endedAt != nil { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }.yuejiListSurface().navigationTitle(tr("停车详情", "Parking details", "Butiran parkir")).numberPadBar()
        .modifier(ParkingPaymentReturn(store: store, sessionID: session.id, review: {
            session.awaitingPaymentReview = false
            message = tr("请核对缴费金额和到期时间，再确认并记账。", "Review amount and expiry in Payment and reminder, then confirm and record.", "Semak amaun dan tamat dalam Bayaran dan peringatan, kemudian sahkan dan rekod.")
        }))
        .onChange(of: store.sessions.first(where: { $0.id == session.id })?.awaitingPaymentReview) { _, value in
            session.awaitingPaymentReview = value
        }
        .onReceive(store.$sessions) { sessions in
            if let updated = sessions.first(where: { $0.id == session.id }), updated.automaticDeparture == true, session.endedAt != updated.endedAt {
                session = updated
            }
        }
        .onAppear {
            guard !initialized else { return }; initialized = true
            until = session.paidUntil ?? Date().addingTimeInterval(3600)
            amount = session.paidCents.map { Currency.input($0, "MYR") } ?? ""
        }
        .task(id: photo) {
            guard let photo else { return }; busy = true; defer { busy = false }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self), data.count <= 20_000_000,
                      let image = UIImage(data: data) else { throw CloudFailure.invalidResponse }
                let scale = min(1, 1200 / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                try Task.checkCancellation()
                session.photo = resized.jpegData(compressionQuality: 0.7); save()
            } catch is CancellationError { } catch { message = tr("无法读取照片", "Unable to read photo", "Tidak dapat membaca foto") }
        }
        .task(id: receipt) {
            guard let receipt else { return }; busy = true; defer { busy = false }
            do {
                guard let data = try await receipt.loadTransferable(type: Data.self), data.count <= 20_000_000 else { throw CloudFailure.invalidResponse }
                let text = try await ReceiptOCR.read(data); try Task.checkCancellation()
                receiptText = String(text.prefix(12000))
                message = tr("请从识别文字核对地点、金额及完整日期时间，再确认付款。模糊资料不会自动填写。", "Review place, amount and full date/time from the recognized text before confirming. Ambiguous details are not filled automatically.", "Semak tempat, amaun dan tarikh/masa penuh daripada teks sebelum mengesahkan. Butiran kabur tidak diisi automatik.")
            } catch is CancellationError { } catch { message = tr("截图识别失败，请手动填写", "Screenshot recognition failed; enter details manually", "Pengecaman gagal; isi butiran sendiri") }
        }
        .sheet(item: $expenseDraft) { draft in
            ExpenseEditor(original: editingExpense ? draft : nil, initialDraft: editingExpense ? nil : draft, reviewDuplicates: true, onSaved: {
                if !editingExpense {
                    if session.expenseID == nil { session.expenseID = draft.id }
                    else if !session.ledgerIDs.contains(draft.id) { session.renewalExpenseIDs = (session.renewalExpenseIDs ?? []) + [draft.id] }
                }
                session.awaitingPaymentReview = false
                save()
            })
        }
        .alert(tr("删除停车记录？", "Delete parking record?", "Padam rekod parkir?"), isPresented: $deleting) {
            Button(tr("删除", "Delete", "Padam"), role: .destructive) {
                do { try store.delete(session); dismiss() } catch { message = error.localizedDescription }
            }
            Button(tr("取消", "Cancel", "Batal"), role: .cancel) {}
        } message: { Text(tr("会移除照片和提醒，账本中的消费不会删除。", "Removes the photo and reminder, but keeps ledger expenses.", "Memadam foto dan peringatan tetapi mengekalkan belanja lejar.")) }
    }
}
