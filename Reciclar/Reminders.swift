import BackgroundTasks
import ReciclarCore
import SwiftUI
import UserNotifications

@MainActor
@Observable
final class RecyclingAlerts {
    static let taskID = "com.rgllm.reciclar.availability"
    private let centre = UNUserNotificationCenter.current()
    private let reminderID = "weekly"
    private(set) var reminder = UserDefaults.standard.object(forKey: "weekly") as? Date
    private(set) var readings =
        UserDefaults.standard.data(forKey: "alerts").flatMap {
            try? JSONDecoder().decode([String: [String: FillReading]].self, from: $0)
        } ?? [:]
    {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(readings), forKey: "alerts") }
    }

    // A missing selection preserves all-material alerts saved by 1.5.
    private(set) var materials =
        UserDefaults.standard.data(forKey: "alert.materials").flatMap {
            try? JSONDecoder().decode([String: Set<WasteCategory.ID>].self, from: $0)
        } ?? [:]
    {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(materials), forKey: "alert.materials") }
    }

    private func authorize() async throws {
        guard try await centre.requestAuthorization(options: [.alert, .sound]) else {
            throw PermissionDenied()
        }
    }

    struct PermissionDenied: Error {}

    func setReminder(_ date: Date?) async throws {
        if let date {
            try await authorize()
            let content = UNMutableNotificationContent()
            content.title = "Dia de reciclar"
            content.body = "Prepara as embalagens e consulta os pontos perto de ti."
            content.sound = .default
            let time = Calendar.current.dateComponents([.weekday, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
            try await centre.add(UNNotificationRequest(identifier: reminderID, content: content, trigger: trigger))
        } else {
            centre.removePendingNotificationRequests(withIdentifiers: [reminderID])
        }
        reminder = date
        UserDefaults.standard.set(date, forKey: reminderID)
    }

    func selected(at location: Ecoponto) -> Set<WasteCategory.ID> {
        guard readings[location.id] != nil else { return [] }
        return materials[location.id] ?? location.acceptedCategoryIDs
    }

    func set(_ categories: Set<WasteCategory.ID>, at location: Ecoponto) async throws {
        if categories.isEmpty {
            disable(location.id)
            return
        }
        try await authorize()
        materials[location.id] = categories
        if readings[location.id] == nil { readings[location.id] = [:] }
        await update([location])
        schedule()
    }

    func rename(_ id: String, to published: String) {
        guard let saved = readings.removeValue(forKey: id) else { return }
        let selected = materials.removeValue(forKey: id)
        if readings[published] == nil {
            readings[published] = saved
            materials[published] = selected
        }
    }

    func disable(_ id: String) {
        readings[id] = nil
        materials[id] = nil
        centre.removePendingNotificationRequests(withIdentifiers: [id])
        if readings.isEmpty { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID) }
    }

    func schedule() {
        guard !readings.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date.now.addingTimeInterval(6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    func refresh() async {
        schedule()
        let client = HTTPReciclarClient(configuration: .init(baseURL: AppDependencies.resolvedBaseURL))
        var ids = Array(readings.keys)
        while !ids.isEmpty && !Task.isCancelled {
            let batch = Array(ids.prefix(MapTilePolicy.favouriteBatchLimit))
            ids.removeFirst(batch.count)
            if let result = try? await client.fetchLocations(ids: batch) {
                await update(result.locations)
            }
        }
    }

    func update(_ locations: [Ecoponto]) async {
        guard !readings.isEmpty else { return }
        for location in locations {
            guard var previous = readings[location.id] else { continue }
            var changes: Set<String> = []
            for container in location.containers {
                guard let reading = container.fillReading, reading.recordedAt <= .now else { continue }
                if let old = previous[container.id] {
                    guard reading.recordedAt > old.recordedAt else { continue }
                    if selected(at: location).contains(container.category.id),
                        FillReadingPolicy.regainedSpace(from: old, to: reading)
                    {
                        changes.insert(container.category.name)
                    }
                }
                previous[container.id] = reading
            }
            if previous != readings[location.id] { readings[location.id] = previous }
            guard !changes.isEmpty else { continue }
            let content = UNMutableNotificationContent()
            content.title = location.displayName
            content.body = "A última leitura indica espaço para " + changes.sorted().joined(separator: ", ") + "."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            try? await centre.add(UNNotificationRequest(identifier: location.id, content: content, trigger: trigger))
        }
    }
}

struct ReminderSettings: View {
    @Environment(AppModel.self) private var model
    @State private var date = Date.now.addingTimeInterval(3600)
    @State private var error: String?

    var body: some View {
        Form {
            Section("Lembrete semanal") {
                if let reminder = model.alerts.reminder {
                    Text(reminder, format: .dateTime.weekday(.wide).hour().minute())
                    Button("Desativar lembrete", role: .destructive) {
                        Task { try? await model.alerts.setReminder(nil) }
                    }
                }
                Picker(
                    "Dia da semana",
                    selection: Binding(
                        get: { Calendar.current.component(.weekday, from: date) },
                        set: { weekday in
                            let calendar = Calendar.current
                            let delta = weekday - calendar.component(.weekday, from: date)
                            date = calendar.date(byAdding: .day, value: delta, to: date) ?? date
                        }
                    )
                ) {
                    ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                        Text(Calendar.portuguese.weekdaySymbols[day - 1].capitalized).tag(day)
                    }
                }
                DatePicker("Hora", selection: $date, displayedComponents: .hourAndMinute)
                Button("Guardar lembrete semanal") {
                    Task { await save { try await model.alerts.setReminder(date) } }
                }
            }
            Section {
                ForEach(model.favouriteIDs, id: \.self) { id in
                    if let place = model.snapshot.location(id: id) {
                        DisclosureGroup {
                            ForEach(place.acceptedCategories) { category in
                                let selection = model.alerts.selected(at: place)
                                let enabled = selection.contains(category.id)
                                let hasReading = place.containers.contains {
                                    $0.category.id == category.id && $0.fillReading != nil
                                }
                                Toggle(
                                    isOn: Binding(
                                        get: { enabled },
                                        set: { on in
                                            let next =
                                                on ? selection.union([category.id]) : selection.subtracting([category.id])
                                            Task { await save { try await model.alerts.set(next, at: place) } }
                                        }
                                    )
                                ) {
                                    Label {
                                        Text(WasteCategoryPresentation.title(for: category))
                                    } icon: {
                                        Image(systemName: WasteCategoryPresentation.symbol(for: category))
                                            .foregroundStyle(WasteCategoryPresentation.color(for: category))
                                    }
                                }
                                .disabled(!enabled && !hasReading)
                            }
                            if model.alerts.readings[id] != nil {
                                Button("Desativar todos", role: .destructive) { model.alerts.disable(id) }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.pointTitle).font(.headline)
                                let names = place.acceptedCategories.filter {
                                    model.alerts.selected(at: place).contains($0.id)
                                }
                                Text(
                                    names.isEmpty
                                        ? "Escolher materiais"
                                        : names.map { WasteCategoryPresentation.title(for: $0) }.joined(separator: " · ")
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } else if model.alerts.readings[id] != nil {
                        Button("Desativar aviso de ecoponto sem dados") { model.alerts.disable(id) }
                    }
                }
                if model.favouriteIDs.isEmpty { Text("Guarda um ecoponto com leituras para receber avisos.") }
            } header: {
                Text("Avisos de espaço")
            } footer: {
                Text(
                    "Recebes um aviso quando uma nova leitura passa de 90 % ou mais para menos de 90 %. A atualização depende da fonte e do iOS. Não é em tempo real."
                )
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Lembretes")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let reminder = model.alerts.reminder { date = reminder } }
    }

    private func save(_ action: () async throws -> Void) async {
        error = nil
        do { try await action() } catch is RecyclingAlerts.PermissionDenied {
            error = "Ativa as notificações da Reciclar nas Definições."
        } catch { self.error = "Não foi possível guardar. Tenta novamente." }
    }
}

extension Calendar {
    fileprivate static var portuguese: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "pt_PT")
        return calendar
    }
}
