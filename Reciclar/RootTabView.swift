import SwiftUI

struct RootTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            Tab("Mapa", systemImage: "map", value: AppTab.map) {
                MapTabView()
            }
            Tab("Separação", systemImage: "arrow.3.trianglepath", value: AppTab.sorting) {
                SortingGuideTabView()
            }
            Tab("Favoritos", systemImage: "star", value: AppTab.favourites) {
                FavouritesView()
            }
        }
        .tint(MapPalette.brand)
        .sensoryFeedback(.selection, trigger: model.favouriteIDs)
        .sensoryFeedback(.selection, trigger: model.savedReturns.map(\.id))
        .tabBarMinimizeBehavior(.never)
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
        RootTabView()
            .environment(model)
            .environment(\.locale, Locale(identifier: "pt_PT"))
            .task { await model.start() }
    }
}
