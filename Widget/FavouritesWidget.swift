import SwiftUI
import WidgetKit

struct FavouriteEntry: TimelineEntry {
    let date = Date()
    var places: [PlaceSummary] = []
}

struct FavouriteProvider: TimelineProvider {
    func placeholder(in context: Context) -> FavouriteEntry { FavouriteEntry() }

    func getSnapshot(in context: Context, completion: @escaping (FavouriteEntry) -> Void) {
        completion(FavouriteEntry(places: PlaceSnapshot.read(from: UserDefaults(suiteName: PlaceSnapshot.group)).favourites))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FavouriteEntry>) -> Void) {
        getSnapshot(in: context) { completion(Timeline(entries: [$0], policy: .never)) }
    }
}

@main
struct FavouritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ReciclarFavourites", provider: FavouriteProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                Label("Favoritos", systemImage: "star.fill").font(.caption.bold()).foregroundStyle(.green)
                if entry.places.isEmpty {
                    Text("Guarda um ponto na app Reciclar.").font(.subheadline)
                }
                ForEach(entry.places.prefix(2)) { place in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.name).font(.subheadline.bold()).lineLimit(1)
                        HStack {
                            Text(place.status)
                            if let date = place.reading { Text(date, style: .relative) }
                        }.font(.caption).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "reciclar://favoritos"))
        }
        .configurationDisplayName("Favoritos")
        .description("Últimas leituras guardadas pela app Reciclar.")
        .supportedFamilies([.systemMedium])
    }
}
