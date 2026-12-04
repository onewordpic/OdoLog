import SwiftUI

@main
struct OdoLogApp: App {
    @State private var store = AppStore.shared
    @State private var obd = OBDSession.shared
    /// BLE link to the "OdoLog Display" dashboard (separate from the OBD adapter's BLEManager).
    @State private var hudLink: HUDLink
    @State private var nav: NavigationEngine

    init() {
        let hudLink = HUDLink()
        let nav = NavigationEngine()
        nav.onSnapshot = { [weak hudLink] in hudLink?.sendNav($0) }
        _hudLink = State(initialValue: hudLink)
        _nav = State(initialValue: nav)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(obd)
                .environment(hudLink)
                .environment(nav)
                .preferredColorScheme(.dark)
                .tint(Theme.lime)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(NavigationEngine.self) private var nav
    @Environment(\.scenePhase) private var scenePhase
    @State private var booted = false

    var body: some View {
        Group {
            if !booted {
                Theme.background.ignoresSafeArea()
            } else if store.mode == nil {
                WelcomeView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: store.mode)
        .task {
            await store.bootstrap()
            #if DEBUG
            await DemoData.seedIfRequested(store)
            #endif
            booted = true
        }
        .onChange(of: scenePhase) { _, phase in
            // Location runs in the background only while a route is active.
            nav.setForeground(phase == .active)
            // Pull changes made on your other devices when coming back.
            if phase == .active, booted, store.mode != nil {
                Task { await store.refresh() }
            }
        }
    }
}

enum AppTab: Hashable { case home, drive, insights, settings }

struct MainTabView: View {
    @State private var tab: AppTab = .home

    var body: some View {
        // Every tab stays alive (keeps scroll and navigation state); only the
        // selected one is visible and interactive.
        ZStack {
            page(.home) { HomeView() }
            page(.drive) { OBDView() }
            page(.insights) { InsightsView() }
            page(.settings) { SettingsView() }
        }
        .overlay(alignment: .bottom) {
            PillTabBar(tabs: [
                (AppTab.home, "house.fill", "Home"),
                (AppTab.drive, "gauge.with.needle.fill", "Drive"),
                (AppTab.insights, "chart.bar.fill", "Insights"),
                (AppTab.settings, "gearshape.fill", "Settings"),
            ], selection: $tab)
            .padding(.bottom, 4)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func page<Content: View>(_ t: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                // Keep the last row of every screen clear of the floating tab bar.
                .safeAreaPadding(.bottom, 76)
        }
            .opacity(tab == t ? 1 : 0)
            .allowsHitTesting(tab == t)
            .accessibilityHidden(tab != t)
    }
}
