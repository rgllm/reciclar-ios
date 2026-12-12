import AppIntents
import ReciclarCore

enum RecyclingDestination: String, AppEnum {
    case glass, paper, packaging, returns, favourites

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Destino"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .glass: "Vidro", .paper: "Papel e cartão", .packaging: "Embalagens",
        .returns: "Pontos de devolução", .favourites: "Favoritos"
    ]
}

struct FindRecycling: AppIntent {
    static let title: LocalizedStringResource = "Procurar pontos de reciclagem"
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Destino") var destination: RecyclingDestination

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRouter.shared.open(destination)
        return .result()
    }
}

struct ReciclarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FindRecycling(), phrases: [
            "Procurar \(\.$destination) na \(.applicationName)",
            "Onde deixar \(\.$destination) com a \(.applicationName)"
        ], shortTitle: "Procurar pontos", systemImageName: "map")
    }
}

@MainActor
final class ShortcutRouter {
    static let shared = ShortcutRouter()
    private var pending: RecyclingDestination?
    weak var model: AppModel? {
        didSet { if let pending { open(pending) } }
    }

    func open(_ destination: RecyclingDestination) {
        guard let model else { pending = destination; return }
        pending = nil
        model.selectedTab = .map
        model.selectedLocationID = nil
        model.selectedReturnPoint = nil
        model.isShowingList = false
        model.isShowingFavourites = destination == .favourites
        switch destination {
        case .favourites: break
        case .returns: model.openReturns()
        case .glass: model.openMap(categories: [WasteCategory.sampleGlass.id])
        case .paper: model.openMap(categories: [WasteCategory.samplePaper.id])
        case .packaging: model.openMap(categories: [WasteCategory.samplePackaging.id])
        }
    }
}
