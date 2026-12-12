import ReciclarCore
import SwiftUI

enum NearbyPlace: Identifiable, Codable {
    case recycling(Ecoponto)
    case deposit(ReturnPoint)

    var id: String {
        switch self {
        case .recycling(let location): "eco:" + location.id
        case .deposit(let point): "return:" + point.id
        }
    }

    var coordinate: Coordinate {
        switch self {
        case .recycling(let location): location.coordinate
        case .deposit(let point): point.coordinate
        }
    }

    var name: String {
        switch self {
        case .recycling(let location): location.displayName
        case .deposit(let point): point.name
        }
    }
}

struct NearbyRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let place: NearbyPlace
    var distance: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                dismiss()
                model.userStartedBrowsing()
                model.chooseArea(place.coordinate)
                switch place {
                case .recycling(let location):
                    if model.snapshot.location(id: location.id) != nil { model.selectedLocationID = location.id }
                case .deposit(let point): model.selectedReturnPoint = point
                }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    if let distance {
                        Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                            .font(.subheadline.bold()).foregroundStyle(Color.accentColor)
                    }
                    switch place {
                    case .recycling(let location):
                        LocationRow(location: location, issues: model.visibleIssues(for: location),
                                    space: model.filter.spaceStatus(of: location), now: model.now)
                        if let date = location.containers.compactMap({ $0.fillReading?.recordedAt }).max() {
                            Text("Última leitura no local · \(date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    case .deposit(let point):
                        Text(point.name).font(.headline)
                        Label(point.kind.portugueseLabel, systemImage: "eurosign.arrow.circlepath")
                            .font(.subheadline)
                        if let address = point.address { Text(address).font(.caption) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            PlaceActions(name: place.name, coordinate: place.coordinate)
        }
    }
}
