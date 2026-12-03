import ActivityKit
import Foundation

/// Shared by the app and the YueJiWidgets extension, so keep it to Foundation and ActivityKit.
/// Labels are localized by the app when the activity starts; the extension has no access to tr().
struct ParkingActivityAttributes: ActivityAttributes, Hashable {
    struct ContentState: Codable, Hashable {
        var startedAt: Date
        /// Only set when it is after startedAt, so timer ranges in the widget are always valid.
        var paidUntil: Date?
        var endedAt: Date?
        /// Confirmed amount paid, already formatted ("RM 3.00").
        var paidText: String?
    }
    struct Labels: Codable, Hashable {
        var parked: String
        var remaining: String
        var expired: String
        var ended: String
        var paidUntil: String
    }
    var sessionID: String
    var title: String
    /// Plate and spot, for example "WXY 1234 · B2 · 118".
    var detail: String
    var labels: Labels
}

extension ParkingActivityAttributes.ContentState {
    /// A paid period the widget can draw: after the start and not yet over when the session ended.
    var paidRange: ClosedRange<Date>? {
        guard let paidUntil, paidUntil > startedAt else { return nil }
        return startedAt...paidUntil
    }
}
