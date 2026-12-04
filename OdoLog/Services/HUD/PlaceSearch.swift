import Foundation
import MapKit

@MainActor @Observable
final class PlaceSearch: NSObject {
    var results: [MKLocalSearchCompletion] = []
    var recents: [SavedPlace] = PlaceSearch.loadRecents()

    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(query: String, near location: CLLocation?) {
        if let loc = location {
            completer.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 50_000,
                                                  longitudinalMeters: 50_000)
        }
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start().mapItems.first
        item?.name = completion.title
        return item
    }

    func item(for place: SavedPlace) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(
            latitude: place.latitude, longitude: place.longitude)))
        item.name = place.name
        return item
    }

    func remember(_ item: MKMapItem, subtitle: String) {
        let c = item.placemark.coordinate
        let place = SavedPlace(name: item.name ?? "Pinned place", subtitle: subtitle,
                               latitude: c.latitude, longitude: c.longitude)
        recents.removeAll { $0.id == place.id || $0.name == place.name }
        recents.insert(place, at: 0)
        recents = Array(recents.prefix(8))
        if let data = try? JSONEncoder().encode(recents) { UserDefaults.standard.set(data, forKey: "hud.recents") }
    }

    func removeRecent(_ place: SavedPlace) {
        recents.removeAll { $0 == place }
        if let data = try? JSONEncoder().encode(recents) { UserDefaults.standard.set(data, forKey: "hud.recents") }
    }

    private static func loadRecents() -> [SavedPlace] {
        guard let data = UserDefaults.standard.data(forKey: "hud.recents") else { return [] }
        return (try? JSONDecoder().decode([SavedPlace].self, from: data)) ?? []
    }
}

extension PlaceSearch: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { results = completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}
