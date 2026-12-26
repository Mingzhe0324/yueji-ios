import ActivityKit
import SwiftUI
import WidgetKit

@main
struct YueJiWidgets: WidgetBundle {
    var body: some Widget {
        ParkingLiveActivityWidget()
        MoonWidget()
        JarWidget()
        BudgetWidget()
        if #available(iOS 18.0, *) {
            QuickAddControl()
        }
    }
}

/// The parking assistant's accent in the app (ParkingViews.swift).
private let parkingGreen = Color(uiColor: .systemGreen)

struct ParkingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ParkingActivityAttributes.self) { context in
            ParkingLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(parkingGreen)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 10) {
                        ParkingTile(ended: context.state.endedAt != nil, size: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if !context.attributes.detail.isEmpty {
                                Text(context.attributes.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ParkingReading(attributes: context.attributes, state: context.state, isStale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ParkingDetails(attributes: context.attributes, state: context.state, isStale: context.isStale).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "parkingsign.circle.fill").foregroundStyle(parkingGreen)
            } compactTrailing: {
                ParkingClock(state: context.state, isStale: context.isStale, running: parkingGreen)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "parkingsign.circle.fill").foregroundStyle(parkingGreen)
            }
            .keylineTint(parkingGreen)
        }
    }
}

/// The app's own tile: a car while it's parked, a tick once it has left.
private struct ParkingTile: View {
    let ended: Bool
    let size: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: ended ? "checkmark" : "car.fill")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(parkingGreen)
            .frame(width: size, height: size)
            .background { shape.fill(LinearGradient(colors: [parkingGreen.opacity(0.3), parkingGreen.opacity(0.19)], startPoint: .top, endPoint: .bottom)) }
            .overlay { shape.strokeBorder(parkingGreen.opacity(0.16), lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}

/// Time left of a paid period, how long it has been over, or the time parked. Text timers tick on their own without app
/// updates.
private struct ParkingClock: View {
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    /// The colour of time that is paid for; on a card the figure stays in the card's own ink, as figures do in the app.
    var running: Color = .primary
    var body: some View {
        if let endedAt = state.endedAt {
            Text(totalText(endedAt.timeIntervalSince(state.startedAt)))
        } else if let range = state.paidRange, !isStale, range.upperBound > Date() {
            Text(timerInterval: range, countsDown: true).foregroundStyle(running)
        } else if let range = state.paidRange {
            Text("+\(Text(timerInterval: range.upperBound...Date.distantFuture, countsDown: false))").foregroundStyle(.orange)
        } else {
            Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
        }
    }
    private func totalText(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}

/// The clock with what it means under it.
private struct ParkingReading: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ParkingClock(state: state, isStale: isStale)
                .font(.title2.weight(.bold).monospacedDigit())
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(meaning).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 92, alignment: .trailing)
    }
    private var meaning: String {
        if state.endedAt != nil { return attributes.labels.ended }
        guard let range = state.paidRange else { return attributes.labels.parked }
        return !isStale && range.upperBound > Date() ? attributes.labels.remaining : attributes.labels.expired
    }
}

/// The paid period as a bar, until when it is paid or since when it stands there, and what was paid.
private struct ParkingDetails: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let range = state.paidRange, state.endedAt == nil {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(isStale || range.upperBound <= Date() ? .orange : parkingGreen)
            }
            HStack(spacing: 8) {
                Text(caption).lineLimit(1)
                Spacer(minLength: 0)
                if let paid = state.paidText { Text(paid).fontWeight(.semibold).monospacedDigit() }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
    private var caption: String {
        if let endedAt = state.endedAt { return attributes.labels.parked + " " + time(state.startedAt) + " – " + time(endedAt) }
        if let range = state.paidRange { return attributes.labels.paidUntil + " " + time(range.upperBound) }
        return attributes.labels.parked + " " + time(state.startedAt)
    }
    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// The Lock Screen's card, laid out like a record in the app: a tile, the place with the plate and the bay, the figure
/// with its meaning at the right.
private struct ParkingLockScreenView: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ParkingTile(ended: state.endedAt != nil, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.title).font(.headline).lineLimit(1)
                    if !attributes.detail.isEmpty {
                        Text(attributes.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 8)
                ParkingReading(attributes: attributes, state: state, isStale: isStale)
            }
            ParkingDetails(attributes: attributes, state: state, isStale: isStale)
        }
        .padding(16)
    }
}
