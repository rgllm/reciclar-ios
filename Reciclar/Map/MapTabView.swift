import ReciclarCore
import SwiftUI

struct MapTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLocationHelp = false
    @State private var showFilters = false
    @State private var showInfo = false
    @State private var panel: MapPanel = .collapsed

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .topTrailing) {
            EcopontoMapView(
                index: model.mapIndex(), revision: model.locationRevision, filter: model.filter,
                selectedID: $model.selectedLocationID, returnPoints: model.filteredReturns,
                selectedReturnPoint: $model.selectedReturnPoint, region: $model.mapRegion,
                showsUserLocation: model.locationService.showsUserLocation, reduceMotion: reduceMotion,
                onUserInteraction: {
                    model.userStartedBrowsing()
                    panel = .collapsed
                },
                attributionBottomInset: 224,
                favourites: Set(model.favouriteIDs + model.savedReturns.map(\.id))
            )
            .ignoresSafeArea()
            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    MapCircleButton(systemImage: "info.circle", accessibilityLabel: "Informação") { showInfo = true }
                    MapCircleButton(
                        systemImage: model.locationService.showsUserLocation ? "location.fill" : "location",
                        accessibilityLabel: "A minha posição"
                    ) {
                        if model.locationService.isDenied {
                            showLocationHelp = true
                        } else {
                            Task { await model.centreOnUser() }
                        }
                    }
                }
            }
            .padding(.trailing, 16).padding(.top, 8)
            GeometryReader { proxy in
                VStack(spacing: 10) {
                    if panel == .collapsed {
                        status.padding(.horizontal, 16).padding(.trailing, 46).padding(.top, 12)
                    }
                    Spacer(minLength: 0)
                    MapDrawer(panel: $panel, height: proxy.size.height, showFilters: $showFilters)
                }
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: panel)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { model.selectedLocation != nil },
                set: { if !$0 { model.selectedLocationID = nil } })
        ) {
            if let location = model.selectedLocation {
                LocationDetailSheet(location: location)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $model.selectedReturnPoint) { point in
            ReturnPointDetailSheet(point: point)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Localização desativada", isPresented: $showLocationHelp) {
            Button("Abrir Definições") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ativa a localização para veres a distância até aos pontos. Também podes pesquisar uma morada.")
        }
        .sheet(isPresented: $showFilters) { MapFilterSheet() }
        .sheet(isPresented: $showInfo) { StatsTabView() }
        .onChange(of: model.selectedLocationID) { if model.selectedLocationID != nil { panel = .collapsed } }
        .onChange(of: model.selectedReturnPoint) { if model.selectedReturnPoint != nil { panel = .collapsed } }
        .onChange(of: model.selectedTab) { panel = .collapsed }
    }

    @ViewBuilder private var status: some View {
        if model.snapshot.isFixtureData {
            MapToast(text: DevelopmentFixtures.bannerText)
        } else if model.isLocating {
            MapToast(text: "A obter a tua posição…")
        } else if let feedback = model.locationFeedback, !model.locationService.isDenied {
            MapToast(text: feedback)
        } else if let message = model.resultsMessage {
            MapToast(text: message)
        } else if let reason = model.mapEmptyReason {
            if MapLoadCopy.offersRetry(reason) {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Tentar novamente", systemImage: "arrow.clockwise")
                }.buttonStyle(.glass)
            } else {
                MapToast(text: MapLoadCopy.title(reason))
            }
        } else if let error = model.lastRefreshError, !model.returnsOnly {
            MapToast(text: error)
        }
    }
}

extension AppModel {
    var resultsMessage: String? {
        guard returnsOnly, !needsZoom else { return nil }
        if let returnMessage { return returnMessage }
        if !returnPoints.isEmpty && visibleReturns.isEmpty { return "Nenhum ponto corresponde aos filtros." }
        return nil
    }
}

enum MapPanel {
    case collapsed, nearby, expanded
}

struct MapDrawer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Binding var panel: MapPanel
    let height: CGFloat
    @Binding var showFilters: Bool
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var bySpace = false
    @State private var headerHeight: CGFloat = 126
    @GestureState private var translation: CGFloat = 0

    private var drawerHeight: CGFloat {
        let base: CGFloat
        switch panel {
        case .collapsed: base = headerHeight
        case .nearby: base = max(height * 0.56, headerHeight + 180)
        case .expanded: base = height - 6
        }
        return max(headerHeight, min(height - 6, base - translation))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Capsule().fill(.tertiary).frame(width: 38, height: 5)
                    .frame(maxWidth: .infinity).frame(height: 22)
                    .accessibilityHidden(true)
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Lugar, loja ou morada", text: $query)
                            .focused($focused)
                            .accessibilityLabel("Pesquisar lugar ou morada")
                            .submitLabel(.search)
                            .onSubmit { focused = false }
                        if !query.isEmpty {
                            Button("Limpar pesquisa", systemImage: "xmark.circle.fill") { query = "" }
                                .labelStyle(.iconOnly).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    if focused || !query.isEmpty {
                        Button("Cancelar") { collapse() }
                    } else {
                        Button {
                            showFilters = true
                        } label: {
                            Label("Mais filtros", systemImage: "slider.horizontal.3").frame(width: 44, height: 44)
                        }
                        .foregroundStyle(MapPalette.brand)
                        .background(MapPalette.brand.opacity(0.12), in: Circle())
                        Button {
                            panel = panel == .collapsed ? .nearby : .collapsed
                        } label: {
                            Label(
                                panel == .collapsed ? "Lista" : "Mapa",
                                systemImage: panel == .collapsed ? "list.bullet" : "map"
                            )
                            .frame(width: 44, height: 44)
                        }
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                        .foregroundStyle(.primary)
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.body.weight(.medium))
                .padding(.horizontal, 16)
                CategoryFilterBar().padding(.top, 5)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                headerHeight = $0
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .updating($translation) { value, state, _ in
                        if abs(value.translation.height) > abs(value.translation.width) {
                            state = value.translation.height
                        }
                    }
                    .onEnded { value in
                        let delta = value.predictedEndTranslation
                        guard abs(delta.height) > max(30, abs(delta.width)) else { return }
                        if delta.height < 0 {
                            panel = panel == .collapsed ? .nearby : .expanded
                        } else if panel == .expanded && !focused && query.isEmpty {
                            panel = .nearby
                        } else {
                            collapse()
                        }
                    })
            if panel != .collapsed || translation < -12 {
                Divider()
                if focused || !query.isEmpty {
                    MapSearchResults(searchText: query, onSelect: collapse)
                } else {
                    NearbyResults(bySpace: $bySpace, expanded: panel == .expanded) { panel = .expanded }
                }
            }
        }
        .frame(height: drawerHeight, alignment: .top)
        .padding(.bottom, panel == .collapsed ? 6 : 0)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            shape.fill(Color(uiColor: .systemBackground).opacity(opaque ? 1 : 0.84))
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.24)))
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 14, y: 3)
        .padding(.horizontal, 8).padding(.bottom, 6)
        .onChange(of: focused) { if focused { panel = .expanded } }
        .onChange(of: panel) {
            if panel == .collapsed {
                focused = false
                query = ""
            }
        }
    }

    private func collapse() {
        focused = false
        query = ""
        panel = .collapsed
    }
}
