import SwiftUI
import MapKit
import CoreLocation

/// Full-screen turn-by-turn navigation. Directions are mirrored to the OdoLog Display over BLE
/// (`NavigationEngine.onSnapshot` → `HUDLink.sendNav`), so this screen is only the phone-side view.
struct NavigateView: View {
    @Environment(NavigationEngine.self) private var nav
    @Environment(HUDLink.self) private var hud
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var follow = true

    var body: some View {
        ZStack {
            map.ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                if let snap = nav.snapshot, nav.isNavigating {
                    ManeuverBanner(snapshot: snap, units: hud.units)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
                if nav.isNavigating {
                    if !follow { recenterButton }
                    TripPanel()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    DestinationSearchPanel()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            .animation(.snappy, value: nav.isNavigating)
        }
        .background(Theme.background)
        .preferredColorScheme(.dark)
        .onAppear {
            nav.requestPermission()
            nav.setForeground(true)
            fitRoute(nav.route)
        }
        .onChange(of: nav.route) { _, route in
            follow = true
            fitRoute(route)
        }
        .onChange(of: nav.lastLocation) { _, loc in
            guard follow, nav.isNavigating, let loc else { return }
            withAnimation(.linear(duration: 0.9)) {
                camera = .camera(MapCamera(centerCoordinate: loc.coordinate, distance: 900,
                                           heading: loc.course >= 0 ? loc.course : 0, pitch: 45))
            }
        }
        .onChange(of: nav.isNavigating) { _, navigating in
            if !navigating {
                follow = true
                withAnimation { camera = .userLocation(fallback: .automatic) }
            }
        }
        .onChange(of: camera.positionedByUser) { _, byUser in
            if byUser { follow = false }
        }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera) {
            if !nav.simulating { UserAnnotation() }
            if let route = nav.route {
                MapPolyline(route.polyline)
                    .stroke(Theme.lime, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
            if let dest = nav.destination {
                Marker(dest.name ?? "Destination", systemImage: "flag.checkered", coordinate: dest.placemark.coordinate)
                    .tint(Theme.coral)
            }
            if nav.simulating, let loc = nav.lastLocation {
                Annotation("", coordinate: loc.coordinate) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .rotationEffect(.degrees(loc.course >= 0 ? loc.course - (camera.camera?.heading ?? 0) : 0))
                        .frame(width: 34, height: 34)
                        .background(Theme.lime, in: .circle)
                        .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls {}  // edge-to-edge map: system controls would sit under the status bar
    }

    private var topBar: some View {
        HStack {
            CircleIconButton(systemImage: nav.isNavigating ? "chevron.down" : "xmark", fill: Theme.card) { dismiss() }
                .accessibilityLabel(nav.isNavigating ? "Minimise" : "Close")
            Spacer()
            DisplayStatusPill()
        }
        .padding(.top, 4)
    }

    private var recenterButton: some View {
        HStack {
            Spacer()
            CircleIconButton(systemImage: "location.fill", tint: Theme.lime, fill: Theme.card, size: 46) {
                follow = true
                if let loc = nav.lastLocation {
                    withAnimation { camera = .camera(MapCamera(centerCoordinate: loc.coordinate, distance: 900,
                                                               heading: max(loc.course, 0), pitch: 45)) }
                }
            }
            .accessibilityLabel("Recenter")
        }
    }

    private func fitRoute(_ route: MKRoute?) {
        guard let route else { return }
        withAnimation {
            camera = .rect(route.polyline.boundingMapRect.insetBy(dx: -900, dy: -900))
        }
    }
}

// MARK: - Maneuver banner

struct ManeuverBanner: View {
    let snapshot: NavSnapshot
    let units: HUDUnits

    private var arrivedNow: Bool { snapshot.maneuver == .arrive && snapshot.distanceToManeuver < 1 }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: snapshot.maneuver.symbolName)
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 78, height: 78)
                .background(Theme.lime, in: .rect(cornerRadius: 20, style: .continuous))
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(arrivedNow ? "Arrived" : HUDFormat.distance(snapshot.distanceToManeuver, units))
                    .font(.system(size: 46, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(snapshot.instruction)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 16)
        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
        .animation(.snappy, value: snapshot)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Trip panel (arrival, time left, distance, Simulate, End)

struct TripPanel: View {
    @Environment(NavigationEngine.self) private var nav
    @Environment(HUDLink.self) private var hud

    var body: some View {
        VStack(spacing: 14) {
            if let s = nav.snapshot {
                HStack(alignment: .top) {
                    stat(HUDFormat.arrival(s.remainingTime), "arrival")
                    Spacer()
                    stat(HUDFormat.duration(s.remainingTime), "left")
                    Spacer()
                    stat(HUDFormat.distance(s.remainingDistance, hud.units), "to go")
                }
                .padding(.horizontal, 6)
            }
            if nav.isRouting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Rerouting…").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            HStack(spacing: 10) {
                Button {
                    nav.setSimulation(!nav.simulating)
                } label: {
                    Label(nav.simulating ? "Simulating" : "Simulate drive", systemImage: "car.side.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(nav.simulating ? Theme.lime : Theme.cardRaised, in: .capsule)
                        .foregroundStyle(nav.simulating ? .black : .white)
                }
                .buttonStyle(.plain)
                Button {
                    nav.stop()
                } label: {
                    Label("End", systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 110, height: 50)
                        .background(Theme.coral, in: .capsule)
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 16)
        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.metric(24)).foregroundStyle(.white).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .frame(minWidth: 80)
    }
}

// MARK: - Destination search

struct DestinationSearchPanel: View {
    @Environment(NavigationEngine.self) private var nav
    @State private var search = PlaceSearch()
    @State private var query = ""
    @State private var resolving = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                TextField("Where to?", text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { if let first = search.results.first { pick(first) } }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.tertiaryText)
                        .accessibilityLabel("Clear")
                }
                if resolving || nav.isRouting { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(Theme.cardRaised, in: .capsule)

            if nav.authorization == .denied || nav.authorization == .restricted {
                HStack {
                    Label("Location is off for OdoLog", systemImage: "location.slash")
                        .font(.footnote).foregroundStyle(Theme.amber)
                    Spacer()
                    Button("Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            if let err = nav.errorMessage {
                Label(err, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.coral)
            }

            if !rows.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        if query.isEmpty {
                            Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 4)
                        }
                        ForEach(rows) { row in
                            Button { row.action() } label: { rowLabel(row) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if let place = row.recent {
                                        Button("Remove", systemImage: "trash", role: .destructive) { search.removeRecent(place) }
                                    }
                                }
                            if row.id != rows.last?.id { Divider().overlay(Theme.stroke) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: query.isEmpty ? 230 : 340)
                .fixedSize(horizontal: false, vertical: true)
            } else if query.isEmpty {
                Text("Search for a place. Directions also show on your dashboard display.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
        .card(padding: 14)
        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
        .disabled(resolving)
        .onChange(of: query) { _, q in search.update(query: q, near: nav.lastLocation) }
    }

    private struct Row: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        var recent: SavedPlace?
        let action: () -> Void
    }

    private var rows: [Row] {
        if query.isEmpty {
            return search.recents.map { place in
                Row(id: "r" + place.id, title: place.name, subtitle: place.subtitle, icon: "clock", recent: place) {
                    start(search.item(for: place), subtitle: place.subtitle)
                }
            }
        }
        return search.results.enumerated().map { i, result in
            Row(id: "s\(i)\(result.title)\(result.subtitle)", title: result.title, subtitle: result.subtitle,
                icon: "mappin.circle.fill") { pick(result) }
        }
    }

    private func rowLabel(_ row: Row) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.lime)
                .frame(width: 34, height: 34)
                .background(Theme.cardRaised, in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(.white).lineLimit(1)
                if !row.subtitle.isEmpty {
                    Text(row.subtitle).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }

    private func pick(_ completion: MKLocalSearchCompletion) {
        Task {
            resolving = true
            defer { resolving = false }
            if let item = await search.resolve(completion) {
                await go(item, subtitle: completion.subtitle)
            }
        }
    }

    private func start(_ item: MKMapItem, subtitle: String) {
        Task {
            resolving = true
            defer { resolving = false }
            await go(item, subtitle: subtitle)
        }
    }

    private func go(_ item: MKMapItem, subtitle: String) async {
        focused = false
        search.remember(item, subtitle: subtitle)
        await nav.navigate(to: item)
        if nav.isNavigating { query = "" }
    }
}

// MARK: - Display status pill

extension HUDLink.LinkState {
    /// OdoLog's wording for the dashboard display link.
    var displayLabel: String {
        switch self {
        case .connected: "Display connected"
        case .connecting: "Waiting for display"
        case .searching: "Looking for display"
        case .poweredOff: "Bluetooth off"
        case .unauthorized: "Bluetooth not allowed"
        case .unsupported: "Bluetooth unavailable"
        }
    }
}

/// Small capsule showing whether the OdoLog Display is connected.
struct DisplayStatusPill: View {
    @Environment(HUDLink.self) private var hud

    var body: some View {
        let connected = hud.state == .connected
        HStack(spacing: 7) {
            Circle()
                .fill(connected ? Theme.lime : Theme.amber)
                .frame(width: 7, height: 7)
                .shadow(color: connected ? Theme.lime : .clear, radius: 4)
            Image(systemName: "rectangle.on.rectangle").font(.caption2.weight(.semibold))
            Text(hud.state.displayLabel).font(.caption.weight(.semibold))
        }
        .foregroundStyle(connected ? .white : Theme.secondaryText)
        .padding(.horizontal, 11)
        .frame(height: 30)
        .background(Theme.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.stroke))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Dashboard display: \(hud.state.displayLabel)")
    }
}
