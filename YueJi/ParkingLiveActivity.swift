import ActivityKit
import Foundation

/// Mirrors the active parking timer on the Lock Screen and in the Dynamic Island.
/// ParkingStore calls sync after every save, so the activity follows the session file: it starts with the
/// timer, updates when the paid end time changes, and ends when the session ends or is deleted.
/// Nothing here writes parking or ledger data.
@MainActor
enum ParkingLiveActivity {
    /// How long a finished timer stays on the Lock Screen, so the total time can still be read.
    static let endedVisibleFor: TimeInterval = 15 * 60

    static func attributes(for session: ParkingSession) -> ParkingActivityAttributes {
        let place = session.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = place.isEmpty ? (session.place?.parkingLocationName ?? tr("停车中", "Parking", "Parkir")) : place
        let detail = [session.plate, session.spotLabel].filter { !$0.isEmpty }.joined(separator: " · ")
        return ParkingActivityAttributes(sessionID: session.id, title: String(title.prefix(80)), detail: String(detail.prefix(80)),
            labels: .init(parked: tr("已停", "Parked", "Diparkir"), remaining: tr("剩余", "Left", "Baki"),
                          expired: tr("已到期", "Expired", "Tamat"), ended: tr("已结束", "Ended", "Tamat"),
                          paidUntil: tr("已付费至", "Paid until", "Dibayar sehingga")))
    }

    static func state(for session: ParkingSession) -> ParkingActivityAttributes.ContentState {
        let paidUntil = session.paidUntil.flatMap { $0 > session.startedAt ? $0 : nil }
        return .init(startedAt: session.startedAt, paidUntil: paidUntil, endedAt: session.endedAt, paidText: session.paidCents.map(money))
    }

    static func content(for session: ParkingSession, now: Date = Date()) -> ActivityContent<ParkingActivityAttributes.ContentState> {
        let value = state(for: session)
        // After the paid time the system redraws the activity as stale, which the widget shows as expired. A date that
        // has passed already would be stale from the start, and iOS shows nothing of such a timer: the widget sees for
        // itself that the time is over.
        let ahead: Date? = value.paidUntil.flatMap { $0 > now ? $0 : nil }
        return ActivityContent(state: value, staleDate: session.endedAt == nil ? ahead : nil)
    }

    /// Re-reads the signed-in person's parking sessions, for example when the app returns to the foreground.
    static func refresh() {
        guard let scope = CloudAccount.shared.researchHistoryScope else { endAll(); return }
        let store = ParkingStore.shared(scope: scope)
        // Before the first load the session list is empty, which would wrongly end a running activity.
        guard store.loaded else { return }
        sync(store.sessions, scope: scope)
    }

    static func sync(_ sessions: [ParkingSession], scope: String) {
        // Sessions belong to one account. Another account's timer must never appear on the Lock Screen.
        guard scope == CloudAccount.shared.researchHistoryScope else { return }
        // The person can still switch Live Activities off for YueJi in iOS Settings; the request below checks that.
        let active = sessions.first { $0.endedAt == nil }
        var showing = false
        for activity in Activity<ParkingActivityAttributes>.activities where [.active, .stale].contains(activity.activityState) {
            let session = sessions.first { $0.id == activity.attributes.sessionID }
            if let session, let active, session.id == active.id, !showing, activity.attributes == attributes(for: session) {
                showing = true
                let next = content(for: session)
                if activity.content.state != next.state || activity.content.staleDate != next.staleDate {
                    Task { await activity.update(next) }
                }
            } else if let session, session.endedAt != nil {
                let summary = content(for: session)
                Task { await activity.end(summary, dismissalPolicy: .after(Date().addingTimeInterval(endedVisibleFor))) }
            } else {
                // Deleted, edited (attributes are fixed once started) or a duplicate.
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        // iOS only starts an activity while the app is in the foreground. A timer detected in the background
        // starts here the next time the app becomes active (AutomaticParkingLifecycle refreshes).
        guard let active, !showing, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            _ = try Activity.request(attributes: attributes(for: active), content: content(for: active), pushType: nil)
        } catch {
            // Not available (background, disabled in Settings or too many activities); the in-app timer is unaffected.
        }
    }

    static func endAll() {
        for activity in Activity<ParkingActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
