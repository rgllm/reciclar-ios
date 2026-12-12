import Foundation

struct PlaceSummary: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let status: String
    let reading: Date?
}

struct PlaceSnapshot: Codable, Equatable {
    static let key = "places.v1"
    static let group = "group.com.rgllm.reciclar"
    var favourites: [PlaceSummary] = []
    var nearby: [PlaceSummary] = []

    static func read(from defaults: UserDefaults?) -> Self {
        guard let data = defaults?.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }
}
