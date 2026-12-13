import ReciclarCore
import SwiftUI

enum WasteCategoryPresentation {
    static func title(for category: WasteCategory) -> String {
        switch RecyclingStream.classifying(name: category.name) {
        case .glass: "Vidro"
        case .paper: "Papel e cartão"
        case .packaging: "Embalagens"
        case nil: category.name
        }
    }

    static func color(for category: WasteCategory) -> Color {
        color(forID: category.id, token: nil, name: category.name)
    }

    static func color(for container: Container) -> Color {
        color(forID: container.category.id, token: container.colorToken, name: container.category.name)
    }

    static func symbol(for category: WasteCategory) -> String {
        if let stream = RecyclingStream.classifying(name: category.name) {
            return symbol(for: stream)
        }
        switch category.id.rawValue {
        case WasteCategory.sampleGlass.id.rawValue: return "wineglass"
        case WasteCategory.samplePaper.id.rawValue: return "newspaper"
        case WasteCategory.samplePackaging.id.rawValue: return "shippingbox"
        default: return symbol(forName: category.name)
        }
    }

    /// Symbol for a destination or category outside the three recycling streams.
    static func symbol(forName name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_PT"))
        if folded.contains("pilha") { return "battery.100" }
        if folded.contains("oleao") || folded.contains("oleo") { return "drop.fill" }
        if folded.contains("volta") { return "eurosign.arrow.circlepath" }
        if folded.contains("farmacia") { return "cross.case" }
        if folded.contains("lampada") || folded.contains("eletric") { return "lightbulb" }
        if folded.contains("ecocentro") || folded.contains("comerciante") || folded.contains("monos") {
            return "building.2"
        }
        if folded.contains("indiferenciado") || folded.contains("lixo comum") { return "trash" }
        if folded.contains("organico") || folded.contains("biorresiduo") { return "leaf" }
        return "arrow.triangle.2.circlepath"
    }

    static func symbol(for chip: WasteFilterChip) -> String {
        switch chip.token {
        case .stream(let stream): symbol(for: stream)
        case .nameKey: symbol(forName: chip.name)
        }
    }

    static func symbol(for stream: RecyclingStream) -> String {
        switch stream {
        case .glass: "wineglass"
        case .paper: "newspaper.fill"
        case .packaging: "shippingbox.fill"
        }
    }

    private static func color(forID id: WasteCategory.ID, token: String?, name: String? = nil) -> Color {
        if let name, let stream = RecyclingStream.classifying(name: name) { return color(for: stream) }
        switch id {
        case WasteCategory.sampleGlass.id: return MapPalette.glass
        case WasteCategory.samplePaper.id: return MapPalette.paper
        case WasteCategory.samplePackaging.id: return MapPalette.packaging
        default: break
        }
        guard let token else { return .secondary }
        switch token.lowercased() {
        case "verde": return MapPalette.glass
        case "azul": return MapPalette.paper
        case "amarelo": return MapPalette.packaging
        default: return color(fromHex: token) ?? .secondary
        }
    }

    static func color(for stream: RecyclingStream) -> Color {
        switch stream {
        case .glass: MapPalette.glass
        case .paper: MapPalette.paper
        case .packaging: MapPalette.packaging
        }
    }

    private static func color(fromHex token: String) -> Color? {
        var hex = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        return Color(red: red, green: green, blue: blue)
    }

}

extension RecyclingStream {
    var shortName: String {
        switch self {
        case .glass: "Vidro"
        case .paper: "Papel"
        case .packaging: "Embalagens"
        }
    }
}

struct MaterialIcon: View {
    let symbol: String
    let color: Color
    @ScaledMetric var side: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.47, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: side, height: side)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: side * 0.31))
            .accessibilityHidden(true)
    }
}
