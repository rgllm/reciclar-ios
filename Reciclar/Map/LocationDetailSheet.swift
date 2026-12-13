import ReciclarCore
import SwiftUI

struct LocationDetailSheet: View {
    let location: Ecoponto
    @State private var showDetails = false
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    materials
                    alternatives
                    community
                    DisclosureGroup("Sobre este ecoponto", isExpanded: $showDetails) { source }
                        .font(.headline)
                    CorrectionButton(place: .recycling(location))
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .id(location.id)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PlaceActions(name: location.pointTitle, coordinate: location.coordinate)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .onAppear {
                model.issueFeedback = nil
                model.refreshReportPositionIfAuthorized()
            }
            .onChange(of: location.id, initial: true) { model.remember(.recycling(location)) }
            .navigationTitle("Ecoponto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.toggleFavourite(location.id) }
                    } label: {
                        Image(systemName: model.isFavourite(location.id) ? "star.fill" : "star")
                    }
                    .accessibilityLabel(model.isFavourite(location.id) ? "Remover dos favoritos" : "Adicionar aos favoritos")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") {
                        model.selectedLocationID = nil
                    }
                    .labelStyle(.iconOnly)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(location.pointTitle)
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let distance = model.distanceOrigin.map({ Geodesy.distanceInMeters(from: $0, to: location.coordinate) }) {
                Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                    .foregroundStyle(.secondary)
            }
            if location.address != nil && location.address?.localizedCaseInsensitiveContains(location.displayName) != true {
                Text(location.displayName).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }

    private var materials: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                ForEach(Array(location.containers.enumerated()), id: \.offset) { index, container in
                    if index > 0 { Divider().padding(.leading, 72) }
                    ContainerSummaryRow(container: container, now: model.now)
                        .padding(.horizontal, 16).padding(.vertical, 13)
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var alternatives: some View {
        ForEach(location.acceptedCategories) { category in
            let filter = LocationFilter(requiredCategories: [category.id])
            if filter.spaceStatus(of: location).availability == .noSpace,
               let other = model.alternative(to: location, category: category.id) {
                Button {
                    model.selectedLocationID = other.id
                    model.chooseArea(other.coordinate, widthKilometres: 0.65)
                } label: {
                    VStack(alignment: .leading) {
                        Label("Com espaço para " + category.name.lowercased(), systemImage: "arrow.triangle.swap")
                        Text(other.pointTitle).font(.subheadline)
                        let distance = Geodesy.distanceInMeters(from: location.coordinate, to: other.coordinate)
                        Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                            .font(.caption.weight(.medium))
                    }
                }
            }
        }
    }

    private var community: some View {
        let issues = model.visibleIssues(for: location)
        let availability = model.reportAvailability(for: location)
        let showsChooser = model.reportChooserLocationID == location.id
        let selection = model.reportDraft.ecopontoID == location.id ? model.reportDraft.selectedIssue : nil
        let canSend = availability.isEnabled && selection != nil && !model.reportDraft.isSubmitting
        return VStack(alignment: .leading, spacing: 12) {
            if !issues.isEmpty {
                Text("Observações da comunidade").font(.headline)
                ForEach(issues) { issue in
                    VStack(alignment: .leading, spacing: 10) {
                        Label(PortugueseRelativeTime.reportedPhrase(kind: issue.kind, from: issue.reportedAt, now: model.now), systemImage: "exclamationmark.bubble")
                            .font(.subheadline)
                        Button("Dar como resolvido") {
                            Task { await model.resolveIssue(for: location, kind: issue.kind) }
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isSubmittingIssue || model.reportDraft.isSubmitting)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                if model.isSubmittingIssue {
                    ProgressView("A enviar…")
                }
            }

            Button {
                model.openReportChooser(for: location)
            } label: {
                Text(IssueReportPolicy.buttonTitle)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(!availability.isEnabled)
            .accessibilityLabel(availability.accessibilityLabel)
            .accessibilityHint(availability.accessibilityHint)

            if let explanation = availability.explanation {
                Text(explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if availability.canRequestPosition {
                Button(IssueReportPolicy.positionCheckTitle) {
                    Task { await model.refreshReportPosition() }
                }
                .accessibilityHint(IssueReportPolicy.positionCheckAccessibilityHint)
            }

            if showsChooser {
                VStack(spacing: 0) {
                    ForEach(Array(CommunityIssueKind.allCases.enumerated()), id: \.element) { index, kind in
                        let selected = selection == kind
                        if index > 0 { Divider().padding(.leading, 16) }
                        Button {
                            model.selectReportIssue(kind, for: location)
                        } label: {
                            HStack {
                                MaterialIcon(symbol: kind == .vandalised ? "wrench.and.screwdriver" : "trash",
                                             color: selected ? MapPalette.brand : .secondary)
                                Text(kind.portugueseLabel)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .imageScale(.large)
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.reportDraft.isSubmitting)
                        .accessibilityLabel(kind.portugueseLabel)
                        .accessibilityHint(kind.reportChoiceAccessibilityHint)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Tipos de problema")

                Button {
                    Task { await model.submitReport(for: location) }
                } label: {
                    Text(model.reportDraft.sendButtonTitle)
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSend)
                .accessibilityLabel(model.reportDraft.sendButtonAccessibilityLabel)
                .accessibilityHint(model.reportDraft.sendButtonAccessibilityHint)

                if model.reportDraft.isSubmitting {
                    ProgressView("A enviar…")
                }
                if let failure = model.reportDraft.failureMessage {
                    Text(failure)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }

            if let feedback = model.issueFeedback {
                Label(feedback, systemImage: "info.circle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Text("Relatos de utilizadores, não verificados pelo operador.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(location.containers) { container in
                VStack(alignment: .leading, spacing: 4) {
                    Text(WasteCategoryPresentation.title(for: container.category)).bold()
                    if let volume = container.volumeLitres { Text("\(volume) litros") }
                    if let collected = container.lastCollectionAt, collected <= model.now {
                        Text("Última recolha " + PortugueseRelativeTime.phrase(from: collected, now: model.now))
                    }
                }.font(.subheadline)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Set(location.containers.compactMap(\.typeDescription)).sorted(), id: \.self) { type in
                    Text(type)
                }
                if let provenance = location.provenance.userFacingLabel {
                    SourceCredit(label: provenance)
                }
                Text(location.coordinate.displayString)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("ecoponto-coordinates:\(coordinateToken)")
                    .accessibilityValue(coordinateToken)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
        }
    }


    /// POSIX coordinates for the store-capture test. The visible text stays in pt-PT.
    private var coordinateToken: String {
        String(
            format: "%.6f,%.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            location.coordinate.latitude,
            location.coordinate.longitude
        )
    }
}

private struct ContainerSummaryRow: View {
    let container: Container
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = WasteCategoryPresentation.color(for: container)
        let space = FillReadingPolicy.status(of: container.fillReading)
        HStack(alignment: .top, spacing: 12) {
            MaterialIcon(symbol: WasteCategoryPresentation.symbol(for: container.category), color: color)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(WasteCategoryPresentation.title(for: container.category)).font(.headline)
                    Spacer()
                    if let reading = container.fillReading {
                        Text("\(reading.percentFull) %")
                            .font(.subheadline.bold()).monospacedDigit()
                            .accessibilityLabel("\(reading.percentFull) por cento ocupado")
                    }
                }
                if let reading = container.fillReading {
                    ProgressView(value: Double(reading.percentFull), total: 100)
                        .tint(color)
                        .animation(reduceMotion ? nil : .easeOut, value: reading.percentFull)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 5) {
                    Image(systemName: MapPalette.symbolName(for: space.availability))
                        .foregroundStyle(MapPalette.color(for: space.availability))
                    Text(space.detailExplanation ?? space.portugueseLabel)
                    if let date = container.fillReading?.recordedAt {
                        let old = now.timeIntervalSince(date) >= 86400
                        Text("· " + PortugueseRelativeTime.phrase(from: date, now: now))
                            .foregroundStyle(.secondary)
                        if old {
                            Image(systemName: "clock.badge.exclamationmark")
                                .foregroundStyle(.orange).accessibilityLabel("Leitura antiga")
                        }
                    }
                }.font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
