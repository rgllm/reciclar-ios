import ReciclarCore
import MapKit
import SwiftUI

/// Directions in Maps and a shareable Apple Maps link for one point.
struct PlaceActions: View {
    let name: String
    let coordinate: Coordinate

    var body: some View {
        HStack(spacing: 12) {
            Button(action: openDirections) {
                Label("Direções", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            ShareLink(item: mapsURL) {
                Label("Partilhar localização", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 30, minHeight: 30)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Partilhar localização")
        }
        .controlSize(.large)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.bar)
    }

    var mapsURL: URL {
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [
            URLQueryItem(name: "ll", value: "\(coordinate.latitude),\(coordinate.longitude)"),
            URLQueryItem(name: "q", value: name),
        ]
        return components.url!
    }

    func openDirections() {
        let item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        item.name = name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}
