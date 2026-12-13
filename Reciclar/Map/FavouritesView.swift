import ReciclarCore
import SwiftUI

struct FavouritesView: View {
    @Environment(AppModel.self) private var model

    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                let saved = model.savedPlaces
                if model.favouriteIDs.isEmpty && saved.isEmpty {
                    ContentUnavailableView {
                        Label("Sem favoritos", systemImage: "star")
                    } description: {
                        Text("Toca na estrela de um ecoponto ou ponto de devolução para o encontrares aqui.")
                    } actions: {
                        Button("Explorar o mapa") { model.selectedTab = .map }.buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section("Pontos guardados") {
                        ForEach(saved) { place in
                            NearbyRow(
                                place: place,
                                distance: model.distanceOrigin.map {
                                    Geodesy.distanceInMeters(from: $0, to: place.coordinate)
                                })
                        }
                        ForEach(model.favouriteIDs, id: \.self) { id in
                            if model.snapshot.location(id: id) == nil {
                                Label(
                                    model.favouriteAvailability(id) == .removedFromSource
                                        ? "Ponto removido da rede" : "A carregar favorito…", systemImage: "star"
                                )
                                .swipeActions {
                                    Button("Remover", role: .destructive) { Task { await model.toggleFavourite(id) } }
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink(value: "reminders") {
                        HStack {
                            MaterialIcon(symbol: "bell.badge", color: MapPalette.brand)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Lembretes e avisos").font(.headline)
                                if let reminder = model.alerts.reminder {
                                    Text(reminder, format: .dateTime.weekday(.wide).hour().minute()).font(.subheadline)
                                }
                                Text(
                                    model.alerts.readings.isEmpty
                                        ? "Configurar avisos de espaço"
                                        : "Avisos ativos em \(model.alerts.readings.count) locais"
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !model.unsavedRecentPlaces.isEmpty {
                    Section("Vistos recentemente") {
                        ForEach(model.unsavedRecentPlaces) { place in
                            NearbyRow(place: model.current(place))
                        }
                        Button("Limpar histórico", role: .destructive) { model.recentPlaces = [] }
                    }
                }
            }
            .navigationDestination(for: String.self) { _ in ReminderSettings() }
            .onChange(of: model.selectedTab) { path = [] }
            .navigationTitle("Favoritos")
            .refreshable { await model.refresh() }
        }
    }
}

extension AppModel {
    var unsavedRecentPlaces: [NearbyPlace] {
        recentPlaces.filter { !$0.saved(in: self) }
    }

    func current(_ place: NearbyPlace) -> NearbyPlace {
        switch place {
        case .recycling(let location): .recycling(snapshot.location(id: location.id) ?? location)
        case .deposit(let point): .deposit(returnPoints.first { $0.id == point.id } ?? point)
        }
    }
}
