import Charts
import ReciclarCore
import SwiftUI

struct StatsTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let statistics = model.statistics {
                    statsList(statistics)
                } else if model.statsStatus == .loading {
                    Section {
                        ProgressView("A carregar estatísticas…")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if model.statsError != nil {
                    Section {
                        Text(model.statsError ?? "")
                            .foregroundStyle(.secondary)
                        Button("Tentar novamente") {
                            Task { await model.refreshStatistics(force: true) }
                        }
                    }
                }

                if let error = model.statsError, model.statistics != nil {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Informação")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.refreshStatistics(force: true) }
            .overlay {
                if model.statistics == nil, model.statsStatus == .idle, model.statsError == nil {
                    ContentUnavailableView(
                        "Sem estatísticas",
                        systemImage: "number",
                        description: Text("Puxa para atualizar quando houver ligação.")
                    )
                }
            }
        }
        .task {
            await model.refreshStatistics(force: false)
        }
    }

    @ViewBuilder
    private func statsList(_ statistics: CatalogStatistics) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Ecopontos", systemImage: "map.fill")
                    .font(.subheadline.bold()).foregroundStyle(MapPalette.brand)
                Text(StatsFormat.integer(statistics.locations.total))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                Text(
                    "\(statistics.locations.districts) distritos · \(statistics.locations.municipalities) concelhos · \(statistics.locations.operators) operadores"
                )
                .font(.subheadline).foregroundStyle(.secondary)
                if let date = statistics.asOf {
                    Text("Atualizado " + PortugueseRelativeTime.phrase(from: date, now: model.now))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)
        } header: {
            Text("Rede de recolha")
        }

        if let containers = statistics.containers {
            Section("Contentores") {
                StatsRow(label: "Total", value: StatsFormat.integer(containers.total))
                if statistics.locations.total > 0 {
                    StatsRow(
                        label: "Média por ecoponto",
                        value: StatsFormat.decimal(Double(containers.total) / Double(statistics.locations.total)))
                }
                Chart(containers.byStream) { stream in
                    let material = RecyclingStream(rawValue: stream.id)
                    BarMark(
                        x: .value("Contentores", stream.count),
                        y: .value("Material", material?.shortName ?? stream.name), height: .fixed(12)
                    )
                    .cornerRadius(6)
                    .foregroundStyle(material.map { WasteCategoryPresentation.color(for: $0) } ?? Color.secondary)
                    .annotation(position: .trailing) {
                        Text(StatsFormat.integer(stream.count)).font(.caption.monospacedDigit())
                    }
                }
                .chartXAxis(.hidden)
                .chartXScale(range: .plotDimension(endPadding: 56))
                .frame(height: CGFloat(containers.byStream.count) * 36)
            }
            if containers.total > 0, containers.withSpaceAvailable <= containers.withUsableReading,
                containers.withUsableReading <= containers.total
            {
                Section {
                    let available = containers.withSpaceAvailable
                    let full = containers.withUsableReading - available
                    let unknown = containers.total - containers.withUsableReading
                    VStack(alignment: .leading, spacing: 16) {
                        Text("\(containers.withUsableReadingPercent) % com leitura válida").font(.headline)
                        Chart {
                            ForEach([available, full, unknown].indices, id: \.self) { index in
                                BarMark(
                                    x: .value("Contentores", [available, full, unknown][index]),
                                    y: .value("Ocupação", "Rede")
                                )
                                .foregroundStyle(
                                    [MapPalette.brand, MapPalette.color(for: .noSpace), Color.secondary.opacity(0.35)][
                                        index])
                            }
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(height: 18).clipShape(Capsule()).accessibilityHidden(true)
                        StatsRow(label: "Com espaço", value: StatsFormat.integer(available))
                        StatsRow(label: "Sem espaço", value: StatsFormat.integer(full))
                        StatsRow(label: "Leitura indisponível", value: StatsFormat.integer(unknown))
                    }.padding(.vertical, 6)
                } header: {
                    Text("Ocupação")
                } footer: {
                    if let note = statistics.fillNote { Text(note) }
                }
            }
        }

        if statistics.containers == nil {
            Section("Contentores para reciclagem") {
                Text("A fonte ainda não disponibilizou a contagem de contentores por material.")
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            Text(
                "Estes números descrevem a rede de recolha. A fonte não fornece toneladas recicladas nem taxas de reciclagem."
            )
            .font(.footnote).foregroundStyle(.secondary)
        }

        if showsDistrictBreakdown(statistics) {
            Section("Ecopontos por distrito") {
                ForEach(statistics.districts) { district in
                    VStack(spacing: 8) {
                        StatsRow(
                            label: PortuguesePlaceName.district(district.name),
                            value: StatsFormat.integer(district.locationCount))
                        ProgressView(
                            value: Double(district.locationCount),
                            total: Double(statistics.districts.map(\.locationCount).max() ?? 1)
                        )
                        .accessibilityHidden(true)
                    }.padding(.vertical, 4)
                }
            }
        }

        Section("Densidade da rede registada") {
            StatsRow(label: "Por 100 km de estrada", value: StatsFormat.decimal(statistics.density.locationsPer100RoadKm))
            StatsRow(label: "Por km²", value: StatsFormat.decimal(statistics.density.locationsPerKm2))
            Text("Calculada com a área e a rede rodoviária de Portugal, incluindo zonas sem cobertura da fonte.")
                .font(.footnote).foregroundStyle(.secondary)
        }

        Section {
            Text(disclaimer(for: statistics))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
        }
    }

    private func showsDistrictBreakdown(_ statistics: CatalogStatistics) -> Bool {
        let total = statistics.districts.reduce(0) { $0 + $1.locationCount }
        return total > 0 && total == statistics.locations.total
    }

    private func disclaimer(for statistics: CatalogStatistics) -> String {
        var parts: [String] = []
        if statistics.isFixtureData {
            parts.append(DevelopmentFixtures.bannerText)
        } else {
            parts.append(statistics.coverageNote)
        }

        return parts.joined(separator: " ")
    }
}

private struct StatsRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 12)
            Text(value)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(value)")
    }
}

enum StatsFormat {
    private static let integers: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "pt_PT")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let decimals: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "pt_PT")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func integer(_ value: Int) -> String {
        integers.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func decimal(_ value: Double) -> String {
        decimals.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func percent(_ value: Int) -> String {
        "\(integer(value)) %"
    }

    static func kilometers(_ value: Double) -> String {
        "\(integer(Int(value.rounded()))) km"
    }

    static func squareKilometers(_ value: Double) -> String {
        "\(integer(Int(value.rounded()))) km²"
    }
}

#Preview {
    PreviewStats()
}

private struct PreviewStats: View {
    @State private var model = AppModel(
        dependencies: .preview(),
        locationService: UserLocationService()
    )

    var body: some View {
        StatsTabView()
            .environment(model)
            .environment(\.locale, Locale(identifier: "pt_PT"))
            .task { await model.start() }
    }
}
