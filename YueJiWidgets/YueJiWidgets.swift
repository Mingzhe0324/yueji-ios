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
private let parkingGreen = Color(red: 0.12, green: 0.65, blue: 0.39)

struct ParkingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ParkingActivityAttributes.self) { context in
            ParkingLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(parkingGreen)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(context.attributes.title).lineLimit(1)
                    } icon: {
                        Image(systemName: "car.fill").foregroundStyle(parkingGreen)
                    }
                    .font(.subheadline.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ParkingClock(state: context.state, isStale: context.isStale, labels: context.attributes.labels)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ParkingDetails(attributes: context.attributes, state: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: "parkingsign.circle.fill").foregroundStyle(parkingGreen)
            } compactTrailing: {
                ParkingClock(state: context.state, isStale: context.isStale, labels: context.attributes.labels, compact: true)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "parkingsign.circle.fill").foregroundStyle(parkingGreen)
            }
            .keylineTint(parkingGreen)
        }
    }
}

/// Time left of a paid period, otherwise time parked. Text timers tick on their own without app updates.
private struct ParkingClock: View {
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    let labels: ParkingActivityAttributes.Labels
    var compact = false
    var body: some View {
        if let endedAt = state.endedAt {
            Text(totalText(endedAt.timeIntervalSince(state.startedAt)))
        } else if let range = state.paidRange, !isStale, range.upperBound > Date() {
            Text(timerInterval: range, countsDown: true)
                .foregroundStyle(parkingGreen)
        } else if state.paidRange != nil {
            Text(compact ? "0:00" : labels.expired).foregroundStyle(.orange)
        } else {
            Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
        }
    }
    private func totalText(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}

/// What the clock means, the plate and spot, and the paid period as a bar.
private struct ParkingDetails: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let range = state.paidRange, state.endedAt == nil {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(isStale ? .orange : parkingGreen)
            }
            HStack(spacing: 6) {
                Text(caption)
                if !attributes.detail.isEmpty {
                    Text("·")
                    Text(attributes.detail).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let paid = state.paidText { Text(paid).fontWeight(.semibold) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
    private var caption: String {
        if state.endedAt != nil { return attributes.labels.ended }
        if let range = state.paidRange {
            if isStale || range.upperBound <= Date() { return attributes.labels.expired }
            return attributes.labels.paidUntil + " " + range.upperBound.formatted(date: .omitted, time: .shortened)
        }
        return attributes.labels.parked + " " + state.startedAt.formatted(date: .omitted, time: .shortened)
    }
}

private struct ParkingLockScreenView: View {
    let attributes: ParkingActivityAttributes
    let state: ParkingActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: state.endedAt == nil ? "car.fill" : "checkmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(parkingGreen, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.title).font(.headline).lineLimit(1)
                    Text(clockLabel).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                ParkingClock(state: state, isStale: isStale, labels: attributes.labels)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120, alignment: .trailing)
            }
            ParkingDetails(attributes: attributes, state: state, isStale: isStale)
        }
        .padding(16)
    }
    private var clockLabel: String {
        if state.endedAt != nil { return attributes.labels.ended }
        if let range = state.paidRange, !isStale, range.upperBound > Date() { return attributes.labels.remaining }
        if state.paidRange != nil { return attributes.labels.expired }
        return attributes.labels.parked
    }
}
