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

extension ReturnPoint {
    public enum Schedule: Equatable, Sendable {
        case open(until: String)
        case closed
    }

    public func isOpen(at date: Date) -> Bool? {
        schedule(at: date).map { $0 != .closed }
    }

    public func schedule(at date: Date) -> Schedule? {
        guard let openingHours else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: coordinate.longitude < -20 ? "Atlantic/Azores" : "Europe/Lisbon")!
        let today = (calendar.component(.weekday, from: date) + 5) % 7
        let now = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let days = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]
        var result = Schedule.closed
        for line in openingHours.components(separatedBy: "|") {
            guard let match = line.wholeMatch(of: /\s*(\p{L}+)(?:-(\p{L}+))?:\s*([0-9]{2}):([0-9]{2})\s*-\s*([0-9]{2}):([0-9]{2})\s*/),
                  let first = days.firstIndex(of: String(match.1)),
                  let last = days.firstIndex(of: String(match.2 ?? match.1)), first <= last,
                  let h1 = Int(match.3), let m1 = Int(match.4), h1 < 24, m1 < 60,
                  let h2 = Int(match.5), let m2 = Int(match.6), m2 < 60, h2 < 24 || (h2 == 24 && m2 == 0)
            else { return nil }
            let start = h1 * 60 + m1
            let end = h2 * 60 + m2
            guard start < end else { return nil }
            if (first...last).contains(today), (start..<end).contains(now) {
                result = .open(until: String(match.5) + ":" + String(match.6))
            }
        }
        return result
    }
}
