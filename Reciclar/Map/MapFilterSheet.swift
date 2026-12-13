import ReciclarCore
import SwiftUI

struct MapFilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onShowList: () -> Void
    var onShowFavourites: () -> Void

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section("No mapa") {
                    Toggle(isOn: Binding(
                        get: { model.showsReturnPoints },
                        set: { _ in model.toggleReturnPoints() }
                    )) {
                        Label("Pontos de devolução", systemImage: "eurosign.arrow.circlepath")
                    }
                    if model.showsReturnPoints {
                        Toggle("Só pontos de devolução", isOn: $model.returnsOnly)
                        Toggle("Aberto agora", isOn: $model.openNow)
                        if model.openNow {
                            Text("Só inclui horários semanais reconhecidos. Os feriados podem ter horários diferentes.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Picker("Tipo", selection: $model.returnKind) {
                            Text("Todos").tag(ReturnPoint.Kind?.none)
                            ForEach(ReturnPoint.Kind.allCases, id: \.self) { kind in
                                Text(kind.portugueseLabel).tag(Optional(kind))
                            }
                        }
                    }
                    Text("Máquinas e balcões que recebem garrafas e latas com depósito e devolvem o valor.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Text("Com várias categorias escolhidas, só aparecem locais que aceitam todas. ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section("Resíduos") {
                    ForEach(model.filterChips) { chip in
                        let selected = model.filter.requiredTokens.contains(chip.token)
                        Button {
                            model.toggleToken(chip.token)
                        } label: {
                            HStack {
                                Label(chip.name, systemImage: WasteCategoryPresentation.symbol(for: chip))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(MapPalette.pin)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }

                Section("Espaço") {
                    Toggle("Com espaço", isOn: Binding(
                        get: { model.filter.requiresSpaceAvailable },
                        set: { _ in model.toggleSpaceAvailable() }
                    ))
                    Text("Leitura mais recente abaixo de 90 %. Não garante que o item caiba, e não usa relatos da comunidade.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label(
                            model.status == .refreshing || model.status == .loading
                                ? "A atualizar…"
                                : "Atualizar dados",
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .disabled(model.status == .refreshing || model.status == .loading)
                    .accessibilityHint("Atualiza os ecopontos, os pontos de devolução e as observações guardados na app.")
                }

                Section {
                    Button("Lista de pontos visíveis", systemImage: "list.bullet") {
                        dismiss()
                        onShowList()
                    }
                    Button("Favoritos", systemImage: "star") {
                        dismiss()
                        onShowFavourites()
                    }
                }

                Section { CorrectionButton(place: nil) }

                if model.filter.isActive || model.returnsOnly || model.returnKind != nil || model.openNow {
                    Section {
                        Button("Limpar filtros", systemImage: "xmark.circle") {
                            model.resetFilters()
                        }
                    }
                }
            }
            .navigationTitle("Filtros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
