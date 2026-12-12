import ReciclarCore
import SwiftUI

struct FavouritesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.savedReturns) { point in
                    NearbyRow(place: .deposit(point))
                        .swipeActions {
                            Button("Remover", role: .destructive) { model.toggleSavedReturn(point) }
                        }
                }
                if model.favouriteIDs.isEmpty && model.savedReturns.isEmpty {
                    ContentUnavailableView(
                        "Sem favoritos",
                        systemImage: "star",
                        description: Text("Podes guardar um ecoponto ou ponto de devolução a partir dos detalhes. Isto não significa que tenha espaço.")
                    )
                } else {
                    ForEach(model.favouriteIDs, id: \.self) { id in
                        if let location = model.snapshot.location(id: id) {
                            Button {
                                model.selectedLocationID = id
                                model.mapRegion = .fitting([location.coordinate])
                                dismiss()
                                model.isShowingFavourites = false
                                model.selectedTab = .map
                            } label: {
                                LocationRow(
                                    location: location,
                                    issues: model.visibleIssues(for: location),
                                    space: LocationFilter().spaceStatus(of: location),
                                    now: model.now
                                )
                            }
                            .foregroundStyle(.primary)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Ecoponto guardado")
                                    .font(.headline)
                                Text(favouriteDetail(model.favouriteAvailability(id)))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Favorito sem dados atuais")
                            .swipeActions {
                                Button("Remover", role: .destructive) {
                                    Task { await model.toggleFavourite(id) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Favoritos")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }

    private func favouriteDetail(_ availability: FavouriteAvailability) -> String {
        switch availability {
        case .available:
            ""
        case .pending:
            "Ainda estou a carregar os dados deste favorito."
        case .removedFromSource:
            "Este ecoponto já não consta da fonte. O favorito ficou guardado neste aparelho."
        }
    }
}

struct LocationListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var origin: Coordinate? {
        model.locationService.showsUserLocation ? model.locationService.displayFix?.coordinate : nil
    }

    private var places: [(place: NearbyPlace, distance: Double)] {
        let centre = origin ?? Coordinate(latitude: model.mapRegion.center.latitude, longitude: model.mapRegion.center.longitude)
        let items = model.visibleListLocations.map(NearbyPlace.recycling) + model.visibleReturns.map(NearbyPlace.deposit)
        return items.map { (place: $0, distance: Geodesy.distanceInMeters(from: centre, to: $0.coordinate)) }
            .sorted { ($0.distance, $0.place.id) < ($1.distance, $1.place.id) }
    }

    var body: some View {
        NavigationStack {
            let results = places
            Group {
                if results.isEmpty {
                    emptyState
                } else {
                    List {
                        Section(origin == nil ? "Distância ao centro do mapa" : "Distância à tua posição") {
                            ForEach(results, id: \.place.id) { item in
                                NearbyRow(place: item.place, distance: item.distance)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Nesta zona")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let reason = model.mapEmptyReason, MapLoadCopy.offersRetry(reason) {
            ContentUnavailableView {
                Label(MapLoadCopy.title(reason), systemImage: MapLoadCopy.symbol(reason))
            } description: {
                Text(MapLoadCopy.detail(reason, error: model.lastRefreshError))
            } actions: {
                Button("Tentar novamente") {
                    Task { await model.refresh() }
                }
            }
        } else if model.mapEmptyReason == .noMatches {
            ContentUnavailableView {
                Label(MapLoadCopy.title(.noMatches), systemImage: MapLoadCopy.symbol(.noMatches))
            } description: {
                Text(MapLoadCopy.detail(.noMatches, error: nil))
            } actions: {
                Button("Limpar filtros") { model.resetFilters() }
            }
        } else if let reason = model.mapEmptyReason {
            ContentUnavailableView(
                MapLoadCopy.title(reason),
                systemImage: MapLoadCopy.symbol(reason),
                description: Text(MapLoadCopy.detail(reason, error: model.lastRefreshError))
            )
        } else {
            ContentUnavailableView(
                "Sem pontos para mostrar",
                systemImage: "mappin.slash",
                description: Text("Experimenta outra zona ou altera os filtros.")
            )
        }
    }
}

struct LocationRow: View {
    let location: Ecoponto
    let issues: [VisibleCommunityIssue]
    let space: LocationSpaceStatus
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(location.displayName)
                .font(.headline)
            if let place = location.placeLine {
                Text(place)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(location.acceptedCategories) { category in
                    Label(category.name, systemImage: WasteCategoryPresentation.symbol(for: category))
                        .font(.caption)
                        .foregroundStyle(WasteCategoryPresentation.color(for: category))
                }
            }
            HStack(spacing: 4) {
                Image(systemName: MapPalette.symbolName(for: space.availability))
                    .foregroundStyle(MapPalette.color(for: space.availability))
                    .accessibilityHidden(true)
                Text(space.portugueseLabel)
                    .foregroundStyle(.primary)
            }
            .font(.caption.weight(.semibold))
            if !issues.isEmpty {
                ForEach(issues) { issue in
                    Text(PortugueseRelativeTime.reportedPhrase(kind: issue.kind, from: issue.reportedAt, now: now))
                        .font(.caption)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [location.displayName]
        if let place = location.placeLine {
            parts.append(place)
        }
        let categories = location.acceptedCategories.map(\.name).joined(separator: ", ")
        if !categories.isEmpty {
            parts.append(categories)
        }
        parts.append(space.accessibilityLabel)
        for issue in issues {
            parts.append(PortugueseRelativeTime.reportedPhrase(kind: issue.kind, from: issue.reportedAt, now: now))
        }
        return parts.joined(separator: ". ")
    }
}
