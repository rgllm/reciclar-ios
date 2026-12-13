import MapKit
import SwiftUI
import WatchConnectivity

final class WatchReceiver: NSObject, WCSessionDelegate {
    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated { self.session(session, didReceiveApplicationContext: session.receivedApplicationContext) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        if let data = context[PlaceSnapshot.key] as? Data {
            UserDefaults.standard.set(data, forKey: PlaceSnapshot.key)
        }
    }
}

@main
struct ReciclarWatch: App {
    private let receiver = WatchReceiver()
    @AppStorage(PlaceSnapshot.key) private var data = Data()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                let snapshot = (try? JSONDecoder().decode(PlaceSnapshot.self, from: data)) ?? PlaceSnapshot()
                List {
                    if snapshot.favourites.isEmpty && snapshot.nearby.isEmpty {
                        Text("Explora o mapa no iPhone para sincronizar os pontos.")
                    }
                    section("Favoritos", places: snapshot.favourites)
                    section("Na zona do iPhone", places: snapshot.nearby)
                }
                .navigationTitle("Reciclar")
            }
        }
    }

    private func section(_ title: String, places: [PlaceSummary]) -> some View {
        Section(title) {
            ForEach(places) { place in
                Button {
                    let item = MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil)
                    item.name = place.name
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                } label: {
                    VStack(alignment: .leading) {
                        Text(place.name).font(.headline)
                        Label(place.status, systemImage: place.statusSymbol)
                            .font(.body.bold())
                            .foregroundStyle(place.hasSpace == false ? Color.red : place.hasSpace == true ? .green : .primary)
                        if let date = place.reading { Text(date, style: .relative).font(.caption2) }
                        Label("Ir a pé", systemImage: "figure.walk").font(.callout.bold()).foregroundStyle(.cyan)
                    }
                }
            }
        }
    }
}
