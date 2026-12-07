import SwiftUI

@main
struct OdoLogApp: App {
    @State private var store = AppStore.shared
    @State private var obd = OBDSession.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(obd)
                .preferredColorScheme(.dark)
                .tint(Theme.lime)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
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
            KeyboardDismisser.shared.install()
            await store.bootstrap()
            #if DEBUG
            await DemoData.seedIfRequested(store)
            #endif
            booted = true
        }
        .onChange(of: scenePhase) { _, phase in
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
