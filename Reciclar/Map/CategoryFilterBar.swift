import ReciclarCore
import SwiftUI

struct CategoryFilterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if model.filtersActive {
                    Button("Limpar", systemImage: "xmark.circle.fill") { model.resetFilters() }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                ForEach(RecyclingStream.allCases) { stream in
                    MapFilterChip(
                        title: stream.shortName, systemImage: WasteCategoryPresentation.symbol(for: stream),
                        color: WasteCategoryPresentation.color(for: stream),
                        isSelected: model.filter.requiredTokens.contains(.stream(stream))
                    ) {
                        model.toggleToken(.stream(stream))
                    }
                }
                MapFilterChip(
                    title: "VOLTA", systemImage: "eurosign.arrow.circlepath",
                    color: MapPalette.returnPoint, isSelected: model.returnsOnly
                ) {
                    if model.returnsOnly { model.resetFilters() } else { model.openReturns() }
                }
                MapFilterChip(
                    title: "Com espaço", systemImage: "checkmark.circle.fill",
                    isSelected: model.filter.requiresSpaceAvailable
                ) { model.toggleSpaceAvailable() }
            }
            .padding(.horizontal, 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filtros de resíduos")
    }
}
