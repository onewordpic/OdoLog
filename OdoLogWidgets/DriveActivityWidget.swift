import ActivityKit
import SwiftUI
import WidgetKit

/// Speed, gear and trip distance in the Dynamic Island and on the Lock Screen while driving.
struct DriveActivityWidget: Widget {
    private static let lime = Color(red: 0.80, green: 1.0, blue: 0.22)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            LockScreenDriveView(context: context, tint: Self.lime)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(Self.lime)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(speedText(context.state))
                            .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("km/h").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let gear = context.state.gear {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(gear)
                                .font(.system(size: 40, weight: .semibold, design: .rounded))
                                .foregroundStyle(Self.lime)
                            Text("gear").font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(distanceText(context.state), systemImage: "road.lanes")
                        Spacer()
                        Text(context.attributes.startedAt, style: .timer)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                        if context.state.recording {
                            Image(systemName: "record.circle").foregroundStyle(.red)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 2) {
                    Image(systemName: "speedometer").foregroundStyle(Self.lime)
                    Text(speedText(context.state)).monospacedDigit()
                }
            } compactTrailing: {
                Text(context.state.gear ?? shortDistance(context.state))
                    .foregroundStyle(Self.lime)
                    .monospacedDigit()
            } minimal: {
                Text(speedText(context.state))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Self.lime)
            }
            .keylineTint(Self.lime)
        }
    }
}

private struct LockScreenDriveView: View {
    let context: ActivityViewContext<DriveActivityAttributes>
    let tint: Color

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(speedText(context.state))
                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                Text("km/h").font(.caption).foregroundStyle(.secondary)
            }
            if let gear = context.state.gear {
                VStack(spacing: 0) {
                    Text(gear).font(.system(size: 32, weight: .semibold, design: .rounded)).foregroundStyle(tint)
                    Text("gear").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    if context.state.recording { Circle().fill(.red).frame(width: 7, height: 7) }
                    Text(context.attributes.vehicleName).font(.caption.weight(.semibold)).lineLimit(1)
                }
                Text(distanceText(context.state)).font(.headline.monospacedDigit())
                Text(context.attributes.startedAt, style: .timer)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private func speedText(_ s: DriveActivityAttributes.ContentState) -> String {
    s.speedKmh.map { String(Int($0)) } ?? "—"
}

private func distanceText(_ s: DriveActivityAttributes.ContentState) -> String {
    String(format: "%.1f km", s.distanceKm)
}

private func shortDistance(_ s: DriveActivityAttributes.ContentState) -> String {
    s.distanceKm < 10 ? String(format: "%.1f", s.distanceKm) : String(Int(s.distanceKm))
}
