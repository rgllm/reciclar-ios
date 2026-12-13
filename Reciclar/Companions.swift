import ReciclarCore
import WatchConnectivity
import WidgetKit

extension NearbyPlace {
    var summary: PlaceSummary {
        let status: String
        let date: Date?
        switch self {
        case .recycling(let location):
            let space = LocationFilter().spaceStatus(of: location)
            status = space.portugueseLabel
            date = location.containers.compactMap { $0.fillReading }
                .filter { $0.percentFull == space.percentFull }.map { $0.recordedAt }.max()
        case .deposit(let point):
            status = point.kind.portugueseLabel
            date = nil
        }
        return PlaceSummary(id: id, name: name, latitude: coordinate.latitude,
                            longitude: coordinate.longitude, status: status, reading: date)
    }
}

final class CompanionPublisher: NSObject, WCSessionDelegate {
    private let defaults = UserDefaults(suiteName: PlaceSnapshot.group)

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func publish(_ snapshot: PlaceSnapshot) {
        let previous = PlaceSnapshot.read(from: defaults)
        guard previous != snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: PlaceSnapshot.key)
        if previous.favourites != snapshot.favourites { WidgetCenter.shared.reloadAllTimelines() }
        if WCSession.isSupported() { send(to: .default) }
    }

    private func send(to session: WCSession) {
        guard session.activationState == .activated, session.isWatchAppInstalled,
              let data = defaults?.data(forKey: PlaceSnapshot.key) else { return }
        try? session.updateApplicationContext([PlaceSnapshot.key: data])
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        send(to: session)
    }

    func sessionWatchStateDidChange(_ session: WCSession) { send(to: session) }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}

extension AppModel {
    var distanceOrigin: Coordinate? {
        locationService.showsUserLocation ? locationService.displayFix?.coordinate : nil
    }

    var nearby: [(place: NearbyPlace, distance: Double)] {
        let centre = distanceOrigin ?? Coordinate(latitude: mapRegion.center.latitude, longitude: mapRegion.center.longitude)
        let items = visibleListLocations.map(NearbyPlace.recycling) + visibleReturns.map(NearbyPlace.deposit)
        return items.map { (place: $0, distance: Geodesy.distanceInMeters(from: centre, to: $0.coordinate)) }
            .sorted { ($0.distance, $0.place.id) < ($1.distance, $1.place.id) }
    }

    func publishPlaces() {
        guard !snapshot.isFixtureData else { return }
        let favourites = favouriteIDs.compactMap { snapshot.location(id: $0) }.map(NearbyPlace.recycling)
            + savedReturns.map(NearbyPlace.deposit)
        publisher.publish(PlaceSnapshot(favourites: favourites.prefix(40).map(\.summary),
                                        nearby: nearby.prefix(10).map { $0.place.summary }))
    }
}
