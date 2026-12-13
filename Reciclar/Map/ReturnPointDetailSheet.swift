import ReciclarCore
import SwiftUI

struct ReturnPointDetailSheet: View {
    let point: ReturnPoint
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    accepted
                    if let address = point.address {
                        section("Morada", systemImage: "mappin.circle") {
                            Text(address)
                                .textSelection(.enabled)
                            if let place = point.placeLine {
                                Text(place)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    if !hours.isEmpty {
                        section("Horário", systemImage: "clock") {
                            ForEach(hours, id: \.self) { line in
                                Text(line)
                            }
                        }
                    }
                    CorrectionButton(place: .deposit(point))
                    Text(point.coordinate.displayString)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PlaceActions(name: point.pointTitle, coordinate: point.coordinate)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .onAppear { model.remember(.deposit(point)) }
            .navigationTitle("Ponto de devolução")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    let saved = model.savedReturns.contains { $0.id == point.id }
                    Button(saved ? "Remover dos favoritos" : "Guardar nos favoritos", systemImage: saved ? "star.fill" : "star") {
                        model.toggleSavedReturn(point)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") {
                        model.selectedReturnPoint = nil
                    }
                    .labelStyle(.iconOnly)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(point.pointTitle)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(point.kind.portugueseLabel)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "eurosign.arrow.circlepath")
                        .foregroundStyle(MapPalette.returnPoint)
                }
                .font(.subheadline)
            }
            OpeningLabel(point: point)
        }
    }

    private var accepted: some View {
        section("O que aceita", systemImage: "waterbottle") {
            Text(ReturnPoint.acceptedItems)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The source writes days as "Seg-Sex: 09:00 - 19:00 | Sáb: 09:00 - 13:00".
    private var hours: [String] {
        (point.openingHours ?? "")
            .split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func section(
        _ title: String,
        systemImage: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage).font(.headline)
            VStack(alignment: .leading, spacing: 6, content: content)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        }
    }
}
