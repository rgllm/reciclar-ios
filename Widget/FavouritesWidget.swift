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
                    HStack(spacing: 10) {
                        Image(systemName: place.statusSymbol)
                            .foregroundStyle(place.hasSpace == false ? Color.red : place.hasSpace == true ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(place.name).font(.subheadline.bold()).lineLimit(1)
                                Spacer(minLength: 0)
                                ForEach(Array((place.symbols ?? []).enumerated()), id: \.offset) { _, symbol in
                                    Image(systemName: symbol).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            HStack(spacing: 6) {
                                Text(place.status)
                                if let date = place.reading { Text(date, style: .relative).foregroundStyle(.secondary) }
                                Spacer(minLength: 0)
                                if let percent = place.percentFull {
                                    ProgressView(value: Double(percent), total: 100)
                                        .tint(place.hasSpace == true ? .green : .red).frame(width: 46)
                                    Text("\(percent) %").monospacedDigit().accessibilityLabel("\(percent) por cento ocupado")
                                }
                            }.font(.caption).lineLimit(1)
                        }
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
