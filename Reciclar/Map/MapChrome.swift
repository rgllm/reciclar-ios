import ReciclarCore
import SwiftUI

enum MapPalette {
    static let brand = Color(uiColor: adaptive(0x168653, dark: 0x58D99B))
    static let glass = Color(uiColor: adaptive(0x229653, dark: 0x63D791))
    static let paper = Color(uiColor: adaptive(0x2874D0, dark: 0x73B6FF))
    static let packaging = Color(uiColor: adaptive(0xEAA500, dark: 0xFFD05A))

    private static func adaptive(_ light: Int, dark: Int) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
    static var clusterUIColor: UIColor {
        UIColor(red: 0.18, green: 0.47, blue: 0.96, alpha: 1)
    }

    /// Return points follow the deposit system's colours: turquoise with near-black ink,
    /// a hue no ecoponto state uses. Ink on turquoise is about 10:1.
    static let returnPointUIColor = UIColor(red: 12 / 255, green: 195 / 255, blue: 215 / 255, alpha: 1)
    static let returnPointInkUIColor = UIColor(red: 16 / 255, green: 18 / 255, blue: 17 / 255, alpha: 1)
    static let returnPoint = Color(uiColor: returnPointUIColor)

    static func pinUIColor(for availability: SpaceAvailability) -> UIColor {
        switch availability {
        case .available: adaptive(0x168653, dark: 0x11764B)
        case .noSpace: adaptive(0xD94A42, dark: 0xC93D37)
        case .unknown: adaptive(0x78818C, dark: 0x59636E)
        }
    }

    static func color(for availability: SpaceAvailability) -> Color {
        Color(uiColor: pinUIColor(for: availability))
    }

    static func symbolName(for availability: SpaceAvailability) -> String {
        switch availability {
        case .available: "checkmark.circle.fill"
        case .noSpace: "xmark.circle.fill"
        case .unknown: "questionmark.circle"
        }
    }
}

enum MapPinPresentation {
    static func containerCount(for location: Ecoponto) -> Int {
        location.containers.count
    }

    static func status(for location: Ecoponto, filter: LocationFilter) -> LocationSpaceStatus {
        filter.spaceStatus(of: location)
    }

    static func accessibilityLabel(for location: Ecoponto, status: LocationSpaceStatus) -> String {
        let count = containerCount(for: location)
        let containers = count == 1 ? "1 contentor" : "\(count) contentores"
        return "\(location.displayName). \(status.accessibilityLabel). \(containers)."
    }
}

enum MapLoadCopy {
    static func title(_ reason: MapEmptyReason) -> String {
        switch reason {
        case .zoomIn: "Aproxima o mapa para ver os pontos"
        case .noLocations: "Sem ecopontos nesta zona"
        case .loading: "A carregar ecopontos"
        case .noCachedData: "Esta zona ainda não está guardada"
        case .failedRefresh: "Não foi possível carregar"
        case .noMatches: "Nenhum ecoponto corresponde aos filtros"
        }
    }

    static func detail(_ reason: MapEmptyReason, error: String?) -> String {
        switch reason {
        case .zoomIn:
            "Carregamos os pontos da zona que estás a ver."
        case .noLocations:
            "Esta zona foi carregada e a fonte não tem ecopontos aqui. A cobertura disponível é limitada."
        case .loading:
            "A carregar esta zona. Podes continuar a usar o mapa."
        case .noCachedData:
            "Isto não significa que não existam ecopontos. Tenta atualizar."
        case .failedRefresh:
            error ?? "Não foi possível obter os ecopontos desta zona."
        case .noMatches:
            "Os filtros pedem locais que aceitem todas as categorias escolhidas."
        }
    }

    static func symbol(_ reason: MapEmptyReason) -> String {
        switch reason {
        case .zoomIn: "plus.magnifyingglass"
        case .noLocations: "mappin.slash"
        case .loading: "map"
        case .noCachedData: "arrow.down.circle"
        case .failedRefresh: "exclamationmark.triangle"
        case .noMatches: "line.3.horizontal.decrease.circle"
        }
    }

    static func offersRetry(_ reason: MapEmptyReason) -> Bool {
        reason == .failedRefresh || reason == .noCachedData
    }
}

struct MapCircleButton: View {
    @ScaledMetric(relativeTo: .body) private var size = 44.0
    let systemImage: String
    let accessibilityLabel: String
    var accessibilityHint: String?
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: resolvedSize, height: resolvedSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .disabled(disabled)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHintIfPresent(accessibilityHint)
    }

    private var resolvedSize: CGFloat { min(max(size, 44), 56) }
}

struct MapFilterChip: View {
    let title: String
    var systemImage: String?
    var color = MapPalette.brand
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? color.opacity(0.18) : Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay { if isSelected { Capsule().strokeBorder(color, lineWidth: 1.5) } }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct MapToast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
            .accessibilityAddTraits(.updatesFrequently)
    }
}

extension View {
    @ViewBuilder
    func accessibilityHintIfPresent(_ hint: String?) -> some View {
        if let hint, !hint.isEmpty {
            accessibilityHint(hint)
        } else {
            self
        }
    }
}
