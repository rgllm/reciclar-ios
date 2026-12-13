import ReciclarCore
import SwiftUI

struct SortingGuideTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var browseAll = false
    @State private var query = ""
    @State private var selectedFilter: SortingGuideFilter = .all

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty && selectedFilter == .all && !browseAll {
                    Section {
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.flexible(), spacing: 12),
                                count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12
                        ) {
                            ForEach([SortingGuideFilter.glass, .paper, .packaging, .outOfScope]) { filter in
                                Button {
                                    selectedFilter = filter
                                } label: {
                                    HStack {
                                        Text(filter.title).font(.subheadline.bold()).multilineTextAlignment(.leading)
                                        Spacer(minLength: 4)
                                        Image(systemName: filter.systemImage)
                                            .font(.title2.bold()).foregroundStyle(filter.color)
                                            .rotationEffect(.degrees(-12))
                                            .frame(width: 38, height: 38)
                                            .background(filter.color.opacity(0.13), in: Circle())
                                    }
                                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 72)
                                    .background(filter.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                                    .background(
                                        Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 18))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    Button {
                        browseAll = true
                    } label: {
                        Label("Ver todos os resíduos", systemImage: "list.bullet")
                    }
                    if !model.savedEntries.isEmpty {
                        Section("Guardados") {
                            ForEach(model.savedEntries.prefix(3), id: \.self) { id in
                                guideLink(id)
                            }
                        }
                    }
                    if !model.guideSearches.isEmpty {
                        Section {
                            ForEach(model.guideSearches, id: \.self) { term in
                                Button {
                                    query = term
                                } label: {
                                    Label(term, systemImage: "clock.arrow.circlepath")
                                }
                            }
                        } header: {
                            HStack {
                                Text("Pesquisas recentes")
                                Spacer()
                                Button("Limpar") { model.guideSearches = [] }.font(.subheadline)
                            }
                        }
                    }
                    Section("Dúvidas comuns") {
                        ForEach(
                            ["pizza-box", "volta", "coffee-capsule", "glass-bottle", "led-lamp"].filter {
                                !model.savedEntries.contains($0)
                            }, id: \.self
                        ) { id in
                            guideLink(id)
                        }
                    }
                } else if selectedFilter == .saved && model.savedEntries.isEmpty {
                    ContentUnavailableView(
                        "Sem itens guardados", systemImage: "bookmark",
                        description: Text("Usa o marcador na ficha de um item para o guardar."))
                } else if filteredEntries.isEmpty {
                    ContentUnavailableView.search(text: query.isEmpty ? selectedFilter.title : query)
                } else {
                    ForEach(groupedEntries, id: \.destination) { group in
                        Section {
                            ForEach(group.entries, id: \.id) { entry in
                                NavigationLink(value: entry.id) {
                                    SortingGuideRow(entry: entry)
                                }
                            }
                        } header: {
                            SortingGuideSectionHeader(
                                title: group.destination,
                                categoryID: group.categoryID,
                                isOutOfScope: group.isOutOfScope
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 14, for: .scrollContent)
            .navigationTitle("Separação")
            .toolbar {
                if selectedFilter != .all || browseAll {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Início", systemImage: "chevron.left") {
                            browseAll = false
                            selectedFilter = .all
                            query = ""
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(
                        selectedFilter == .saved ? "Mostrar todos" : "Guardados",
                        systemImage: selectedFilter == .saved ? "bookmark.fill" : "bookmark"
                    ) {
                        selectedFilter = selectedFilter == .saved ? .all : .saved
                        query = ""
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { entryID in
                if let entry = model.sortingCatalog.entries.first(where: { $0.id == entryID }) {
                    SortingGuideDetailView(entry: entry)
                        .onAppear { model.rememberSearch(query) }
                }
            }
            .onSubmit(of: .search) { model.rememberSearch(query) }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Onde deito isto?")
            .safeAreaInset(edge: .top, spacing: 0) {
                if selectedFilter != .all || !query.isEmpty || browseAll { filterBar }
            }
        }
    }

    @ViewBuilder private func guideLink(_ id: String) -> some View {
        if let entry = model.sortingCatalog.entries.first(where: { $0.id == id }) {
            NavigationLink(value: entry.id) { SortingGuideRow(entry: entry) }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SortingGuideFilter.allCases) { filter in
                    MapFilterChip(
                        title: filter.title,
                        systemImage: filter.systemImage,
                        color: filter.color,
                        isSelected: selectedFilter == filter
                    ) {
                        selectedFilter = filter
                        browseAll = filter == .all && query.isEmpty
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filtros de reciclagem")
    }

    private var filteredEntries: [SortingEntry] {
        model.sortingCatalog.entries.filter { entry in
            selectedFilter.matches(entry, saved: model.savedEntries) && matchesQuery(entry)
        }
    }

    private var groupedEntries: [SortingGuideGroup] {
        struct Key: Hashable {
            var title: String
            var categoryID: WasteCategory.ID?
            var isOutOfScope: Bool
            var sortRank: Int
        }

        let grouped = Dictionary(grouping: filteredEntries) { entry -> Key in
            if entry.isOutOfScope {
                return Key(title: "Outros resíduos", categoryID: nil, isOutOfScope: true, sortRank: 100)
            }
            if entry.categoryIDs.contains(WasteCategory.sampleGlass.id) {
                return Key(
                    title: WasteCategory.sampleGlass.name,
                    categoryID: WasteCategory.sampleGlass.id,
                    isOutOfScope: false,
                    sortRank: 0
                )
            }
            if entry.categoryIDs.contains(WasteCategory.samplePaper.id) {
                return Key(
                    title: WasteCategory.samplePaper.name,
                    categoryID: WasteCategory.samplePaper.id,
                    isOutOfScope: false,
                    sortRank: 1
                )
            }
            if entry.categoryIDs.contains(WasteCategory.samplePackaging.id) {
                return Key(
                    title: WasteCategory.samplePackaging.name,
                    categoryID: WasteCategory.samplePackaging.id,
                    isOutOfScope: false,
                    sortRank: 2
                )
            }
            return Key(title: entry.destination, categoryID: entry.categoryIDs.first, isOutOfScope: false, sortRank: 50)
        }

        return grouped.keys
            .sorted { lhs, rhs in
                if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            .map { key in
                SortingGuideGroup(
                    destination: key.title,
                    entries: (grouped[key] ?? []).sorted {
                        $0.canonicalName.localizedStandardCompare($1.canonicalName) == .orderedAscending
                    },
                    categoryID: key.categoryID,
                    isOutOfScope: key.isOutOfScope
                )
            }
    }

    private func matchesQuery(_ entry: SortingEntry) -> Bool {
        entry.matchesSearch(query)
    }
}

private struct SortingGuideGroup {
    var destination: String
    var entries: [SortingEntry]
    var categoryID: WasteCategory.ID?
    var isOutOfScope: Bool
}

private enum SortingGuideFilter: String, CaseIterable, Identifiable {
    case all
    case saved
    case glass
    case paper
    case packaging
    case outOfScope

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: "Guardados"
        case .all: "Todos"
        case .glass: "Vidro"
        case .paper: "Papel"
        case .packaging: "Embalagens"
        case .outOfScope: "Outros"
        }
    }

    var color: Color {
        switch self {
        case .glass: MapPalette.glass
        case .paper: MapPalette.paper
        case .packaging: MapPalette.packaging
        case .outOfScope: .indigo
        default: MapPalette.brand
        }
    }

    var systemImage: String {
        switch self {
        case .saved: "bookmark"
        case .all: "line.3.horizontal.decrease.circle"
        case .glass: "wineglass"
        case .paper: "newspaper.fill"
        case .packaging: "shippingbox.fill"
        case .outOfScope: "lightbulb.fill"
        }
    }

    private static let ecopontoStreams: Set<WasteCategory.ID> = [
        WasteCategory.sampleGlass.id,
        WasteCategory.samplePaper.id,
        WasteCategory.samplePackaging.id,
    ]

    func matches(_ entry: SortingEntry, saved: [String]) -> Bool {
        switch self {
        case .saved: saved.contains(entry.id)
        case .all:
            true
        case .glass:
            !entry.isOutOfScope && entry.categoryIDs.contains(WasteCategory.sampleGlass.id)
        case .paper:
            !entry.isOutOfScope && entry.categoryIDs.contains(WasteCategory.samplePaper.id)
        case .packaging:
            !entry.isOutOfScope && entry.categoryIDs.contains(WasteCategory.samplePackaging.id)
        case .outOfScope:
            entry.isOutOfScope || entry.categoryIDs.isDisjoint(with: SortingGuideFilter.ecopontoStreams)
        }
    }
}

private struct SortingGuideSectionHeader: View {
    let title: String
    let categoryID: WasteCategory.ID?
    let isOutOfScope: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(nil)
        }
        .accessibilityElement(children: .combine)
    }

    private var accentColor: Color {
        if isOutOfScope { return .secondary }
        guard let categoryID else { return .secondary }
        return WasteCategoryPresentation.color(
            for: WasteCategory(id: categoryID, name: title)
        )
    }

    private var systemImage: String {
        if isOutOfScope { return "info.circle" }
        guard let categoryID else { return "arrow.3.trianglepath" }
        return WasteCategoryPresentation.symbol(
            for: WasteCategory(id: categoryID, name: title)
        )
    }
}

private struct SortingGuideRow: View {
    let entry: SortingEntry

    var body: some View {
        HStack(spacing: 12) {
            MaterialIcon(symbol: entry.guideSymbol, color: entry.guideColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.canonicalName.capitalizedSentence).font(.body.weight(.medium))
                Text(entry.isOutOfScope ? "Outros resíduos" : entry.destination)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(entry.canonicalName.capitalizedSentence). \(entry.isOutOfScope ? "Outros resíduos" : entry.destination)")
    }
}

struct SortingGuideDetailView: View {
    @Environment(AppModel.self) private var model
    let entry: SortingEntry

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        MaterialIcon(symbol: entry.guideSymbol, color: entry.guideColor)
                        Text(entry.isOutOfScope ? "Fora das recolhas deste guia" : entry.destination)
                            .font(.title3.weight(.semibold))
                    }

                    if !entry.preparation.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Preparação")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(entry.preparation, id: \.self) { step in
                                Label {
                                    Text(step)
                                } icon: {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(MapPalette.brand)
                                }
                            }
                        }
                    }

                    if !entry.exceptions.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Atenção")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(entry.exceptions, id: \.self) { item in
                                Text(item)
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let clarification = entry.clarification {
                        Text(clarification)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            if entry.id == "volta" || (!entry.isOutOfScope && !entry.categoryIDs.isEmpty) {
                Section {
                    Button {
                        if entry.id == "volta" {
                            model.openReturns()
                        } else {
                            model.openMap(categories: entry.categoryIDs)
                        }
                    } label: {
                        Label(entry.mapAction, systemImage: "map")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
            }

            if entry.id != "volta", !entry.isOutOfScope, entry.categoryIDs.isEmpty {
                Section {
                    Text("Este destino não faz parte do mapa de ecopontos.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if !entry.sources.isEmpty {
                Section("Fontes") {
                    ForEach(entry.sources) { source in
                        Link(destination: source.url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(source.title, systemImage: "arrow.up.right").foregroundStyle(MapPalette.brand)
                                Text(source.url.host() ?? source.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                                if let reviewed = source.reviewedOn {
                                    Text("Revisto em \(reviewed.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(source.geographicScope)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Abre a fonte")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .toolbar {
            let saved = model.savedEntries.contains(entry.id)
            Button(saved ? "Remover dos guardados" : "Guardar", systemImage: saved ? "bookmark.fill" : "bookmark") {
                if saved { model.savedEntries.removeAll { $0 == entry.id } } else { model.savedEntries.append(entry.id) }
            }
        }
        .navigationTitle(entry.canonicalName.capitalizedSentence)
        .navigationBarTitleDisplayMode(.inline)
    }

}

extension SortingEntry {
    fileprivate var mapAction: String {
        if id == "volta" { return "Encontrar ponto VOLTA" }
        if categoryIDs.contains(WasteCategory.sampleGlass.id) { return "Encontrar vidrão" }
        if categoryIDs.contains(WasteCategory.samplePaper.id) { return "Encontrar ecoponto azul" }
        if categoryIDs.contains(WasteCategory.samplePackaging.id) { return "Encontrar ecoponto amarelo" }
        return "Ver no mapa"
    }

    fileprivate var guideSymbol: String {
        switch id {
        case "volta": return "eurosign.arrow.circlepath"
        case "coffee-capsule": return "cup.and.saucer.fill"
        case "pizza-box": return "takeoutbag.and.cup.and.straw.fill"
        case "led-lamp": return "lightbulb.fill"
        default:
            if let categoryID = categoryIDs.first {
                return WasteCategoryPresentation.symbol(for: WasteCategory(id: categoryID, name: destination))
            }
            return WasteCategoryPresentation.symbol(forName: destination)
        }
    }

    fileprivate var guideColor: Color {
        if id == "volta" { return MapPalette.returnPoint }
        guard let categoryID = categoryIDs.first else { return .indigo }
        return WasteCategoryPresentation.color(for: WasteCategory(id: categoryID, name: destination))
    }
}

extension String {
    fileprivate var capitalizedSentence: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

#Preview {
    PreviewRoot()
}

private struct PreviewRoot: View {
    @State private var model = AppModel(
        dependencies: .preview(),
        locationService: UserLocationService()
    )

    var body: some View {
        SortingGuideTabView()
            .environment(model)
            .environment(\.locale, Locale(identifier: "pt_PT"))
    }
}
