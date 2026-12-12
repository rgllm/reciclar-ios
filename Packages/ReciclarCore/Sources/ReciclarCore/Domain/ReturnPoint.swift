import Foundation

/// A place that takes back deposit drinks containers. Not an ecoponto: it has no
/// containers, fill readings, or community reports.
public struct ReturnPoint: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case automatic
        case manual
        case kiosk

        public var portugueseLabel: String {
            switch self {
            case .automatic: "Máquina de devolução"
            case .manual: "Balcão de devolução"
            case .kiosk: "Quiosque de devolução"
            }
        }
    }

    public var id: String
    public var name: String
    public var kind: Kind
    public var coordinate: Coordinate
    public var district: String?
    public var municipality: String?
    public var locality: String?
    public var address: String?
    public var postalCode: String?
    public var openingHours: String?

    public init(
        id: String,
        name: String,
        kind: Kind,
        coordinate: Coordinate,
        district: String? = nil,
        municipality: String? = nil,
        locality: String? = nil,
        address: String? = nil,
        postalCode: String? = nil,
        openingHours: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.coordinate = coordinate
        self.district = district
        self.municipality = municipality
        self.locality = locality
        self.address = address
        self.postalCode = postalCode
        self.openingHours = openingHours
    }

    /// Postal code and locality, "4950-888 Monção". The address already names the municipality.
    public var placeLine: String? {
        let line = [postalCode, locality].compactMap { $0 }.joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    public static let acceptedItems = "Garrafas de plástico e latas de bebidas com o símbolo do depósito. Ao devolver, recebes o valor do depósito."
}

public struct ReturnPointTile: Sendable {
    public var tile: SlippyTileCoordinate
    public var points: [ReturnPoint]

    public init(tile: SlippyTileCoordinate, points: [ReturnPoint]) {
        self.tile = tile
        self.points = points
    }
}
