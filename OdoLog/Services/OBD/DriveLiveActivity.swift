import ActivityKit
import Foundation

/// Starts, updates and ends the driving Live Activity. It runs while a drive is being
/// recorded (by hand or automatically) and while the Drive dashboard is open.
enum DriveLiveActivity {
    private static var activity: Activity<DriveActivityAttributes>?
    private static var lastState: DriveActivityAttributes.ContentState?
    private static var lastPush = Date.distantPast
    /// Set by the Drive dashboard while it's on screen; it then feeds its own speed and trip.
    static var dashboardOpen = false

    static var isRunning: Bool { activity != nil }

    static func ensureStarted(vehicleName: String) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Pick up one left over from a previous launch instead of stacking a second.
        if let existing = Activity<DriveActivityAttributes>.activities.first {
            activity = existing
            return
        }
        let state = DriveActivityAttributes.ContentState(speedKmh: nil, gear: nil, distanceKm: 0, recording: false)
        activity = try? Activity.request(
            attributes: DriveActivityAttributes(vehicleName: vehicleName, startedAt: .now),
            content: ActivityContent(state: state, staleDate: .now.addingTimeInterval(120))
        )
    }

    /// Throttled to one push every 2 s, or sooner when the gear or recording state changes.
    static func update(speedKmh: Double?, gear: String?, distanceKm: Double, recording: Bool) {
        guard let activity else { return }
        let state = DriveActivityAttributes.ContentState(
            speedKmh: speedKmh.map { $0.rounded() }, gear: gear,
            distanceKm: (distanceKm * 10).rounded() / 10, recording: recording)
        let important = state.gear != lastState?.gear || state.recording != lastState?.recording
        guard state != lastState, important || Date().timeIntervalSince(lastPush) >= 2 else { return }
        lastState = state
        lastPush = .now
        Task { await activity.update(ActivityContent(state: state, staleDate: .now.addingTimeInterval(120))) }
    }

    static func end() {
        guard let activity else { return }
        let final = lastState ?? DriveActivityAttributes.ContentState(speedKmh: nil, gear: nil, distanceKm: 0, recording: false)
        self.activity = nil
        lastState = nil
        Task { await activity.end(ActivityContent(state: final, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(60))) }
    }
}
