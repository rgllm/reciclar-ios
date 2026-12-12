import ReciclarCore
import SwiftUI

extension Ecoponto {
    var pointTitle: String {
        guard let address else { return displayName }
        return address.replacing(/\(\s*([A-Z])\s*\)/) { "(" + $0.1 + ")" }
    }
}

extension ReturnPoint {
    var pointTitle: String {
        name.replacing(/,\s*lda\.?$/.ignoresCase(), with: ", Lda.")
    }
}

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
        case .recycling(let location): location.pointTitle
        case .deposit(let point): point.pointTitle
        }
    }
}

extension NearbyPlace {
    @MainActor func saved(in model: AppModel) -> Bool {
        switch self {
        case .recycling(let location): model.isFavourite(location.id)
        case .deposit(let point): model.savedReturns.contains { $0.id == point.id }
        }
    }

    @MainActor func toggle(in model: AppModel) {
        switch self {
        case .recycling(let location): Task { await model.toggleFavourite(location.id) }
        case .deposit(let point): model.toggleSavedReturn(point)
        }
    }

    @MainActor func show(in model: AppModel) {
        model.userStartedBrowsing()
        model.selectedTab = .map
        model.chooseArea(coordinate, widthKilometres: 0.65)
        switch self {
        case .recycling(let location):
            if model.returnsOnly || !model.filter.matches(location) { model.resetFilters() }
            model.selectedLocationID = location.id
        case .deposit(let point):
            if !model.showsReturnPoints { model.toggleReturnPoints() }
            if model.filter.isActive || model.returnKind != nil || model.openNow { model.resetFilters() }
            model.selectedReturnPoint = point
        }
    }

    func available(filter: LocationFilter, now: Date) -> Bool {
        switch self {
        case .deposit(let point): point.isOpen(at: now) == true
        case .recycling(let location): filter.spaceStatus(of: location).availability == .available
        }
    }
}

struct NearbyResults: View {
    @Environment(AppModel.self) private var model
    @Binding var bySpace: Bool
    let expanded: Bool
    let expand: () -> Void

    var body: some View {
        let points = model.nearby
        let now = model.now
        let ranked =
            bySpace
            ? points.map { ($0, $0.place.available(filter: model.filter, now: now)) }
                .sorted { $0.1 && !$1.1 }.map { $0.0 } : points
        List {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nesta zona").font(.headline)
                    Text(model.distanceOrigin == nil ? "Distância ao centro do mapa" : "Distância à tua posição")
                        .foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                Menu {
                    Picker("Ordenar", selection: $bySpace) {
                        Text("Distância").tag(false)
                        Text("Com espaço ou aberto").tag(true)
                    }
                } label: {
                    Label("Ordenar", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly)
                }
                .frame(minWidth: 44, minHeight: 44)
                if !expanded {
                    Button("Expandir", systemImage: "arrow.up.left.and.arrow.down.right", action: expand)
                        .labelStyle(.iconOnly).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
                }
            }
            .listRowSeparator(.hidden)
            if points.isEmpty {
                if let reason = model.mapEmptyReason {
                    ContentUnavailableView {
                        Label(MapLoadCopy.title(reason), systemImage: MapLoadCopy.symbol(reason))
                    } description: {
                        Text(MapLoadCopy.detail(reason, error: model.lastRefreshError))
                    } actions: {
                        if MapLoadCopy.offersRetry(reason) {
                            Button("Tentar novamente") { Task { await model.refresh() } }
                        } else if model.filtersActive {
                            Button("Limpar filtros") { model.resetFilters() }
                        }
                    }
                } else if let message = model.resultsMessage {
                    Text(message).foregroundStyle(.secondary)
                } else {
                    ProgressView("A carregar…")
                }
            }
            ForEach(ranked, id: \.place.id) { item in
                NearbyRow(place: item.place, distance: item.distance)
            }
        }
        .listStyle(.plain)
        .refreshable { await model.refresh() }
    }
}

struct NearbyRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let place: NearbyPlace
    var distance: Double?

    var body: some View {
        let saved = place.saved(in: model)
        let actions = PlaceActions(name: place.name, coordinate: place.coordinate)
        Button {
            place.show(in: model)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if saved { Image(systemName: "star.fill").foregroundStyle(.orange).font(.caption) }
                    Text(place.name).font(.headline).lineLimit(2)
                    Spacer(minLength: 4)
                    if let distance {
                        Text(
                            Measurement(value: distance, unit: UnitLength.meters),
                            format: .measurement(width: .abbreviated, usage: .road)
                        )
                        .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                switch place {
                case .recycling(let location):
                    let filter = model.selectedTab == .map ? model.filter : LocationFilter()
                    let space = filter.spaceStatus(of: location)
                    let layout =
                        typeSize.isAccessibilitySize || location.acceptedCategories.count > 3
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                        : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        ForEach(location.acceptedCategories) { category in
                            HStack(spacing: 4) {
                                Image(systemName: WasteCategoryPresentation.symbol(for: category))
                                    .foregroundStyle(WasteCategoryPresentation.color(for: category))
                                Text(RecyclingStream.classifying(name: category.name)?.shortName ?? category.name)
                            }
                        }
                    }
                    .font(.caption.weight(.medium))
                    HStack(spacing: 5) {
                        Image(systemName: MapPalette.symbolName(for: space.availability))
                            .foregroundStyle(MapPalette.color(for: space.availability))
                        Text(space.portugueseLabel)
                        if let date = filter.readingDate(at: location) {
                            Text("· " + PortugueseRelativeTime.phrase(from: date, now: model.now)).foregroundStyle(
                                .secondary)
                        }
                    }.font(.caption)
                    ForEach(model.visibleIssues(for: location)) { issue in
                        Label(issue.kind.portugueseLabel, systemImage: "exclamationmark.triangle").font(.caption)
                    }
                case .deposit(let point):
                    Label {
                        Text(point.kind.portugueseLabel)
                    } icon: {
                        Image(systemName: "eurosign.arrow.circlepath").foregroundStyle(MapPalette.returnPoint)
                    }
                    .font(.subheadline)
                    OpeningLabel(point: point)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("place-" + place.id)
        .swipeActions(edge: .leading) {
            Button("Direções", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: actions.openDirections)
                .tint(MapPalette.brand)
        }
        .swipeActions {
            Button(saved ? "Remover" : "Guardar", systemImage: saved ? "star.slash" : "star") { place.toggle(in: model) }
                .tint(.orange)
        }
        .contextMenu {
            Button("Direções", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: actions.openDirections)
            Button(saved ? "Remover dos favoritos" : "Guardar nos favoritos", systemImage: saved ? "star.slash" : "star") {
                place.toggle(in: model)
            }
            ShareLink(item: actions.mapsURL)
        }
    }
}

struct OpeningLabel: View {
    @Environment(AppModel.self) private var model
    let point: ReturnPoint

    var body: some View {
        let hours = point.schedule(at: model.now)
        HStack(spacing: 6) {
            Image(systemName: "clock")
            switch hours {
            case .open(let end): Text("Aberto até às " + end)
            case .closed: Text("Fechado")
            case nil: Text(point.openingHours == nil ? "Sem horário" : "Consultar horário")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(hours != nil && hours != .closed ? MapPalette.brand : .secondary)
    }
}
