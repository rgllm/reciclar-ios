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
    private(set) var readings = UserDefaults.standard.data(forKey: "alerts").flatMap {
        try? JSONDecoder().decode([String: [String: FillReading]].self, from: $0)
    } ?? [:] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(readings), forKey: "alerts") }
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

    func enable(_ location: Ecoponto) async throws {
        try await authorize()
        readings[location.id] = [:]
        await update([location])
        schedule()
    }

    func rename(_ id: String, to published: String) {
        guard let saved = readings.removeValue(forKey: id) else { return }
        if readings[published] == nil { readings[published] = saved }
    }

    func disable(_ id: String) {
        readings[id] = nil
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
                    if FillReadingPolicy.regainedSpace(from: old, to: reading) {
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
                DatePicker("Dia e hora", selection: $date)
                Button("Guardar lembrete semanal") {
                    Task { await save { try await model.alerts.setReminder(date) } }
                }
            }
            Section {
                ForEach(model.favouriteIDs, id: \.self) { id in
                    if let place = model.snapshot.location(id: id) {
                        Toggle(place.displayName, isOn: Binding(
                            get: { model.alerts.readings[id] != nil },
                            set: { enabled in
                                if enabled {
                                    Task { await save { try await model.alerts.enable(place) } }
                                } else {
                                    model.alerts.disable(id)
                                }
                            }
                        ))
                        .disabled(model.alerts.readings[id] == nil && !place.containers.contains { $0.fillReading != nil })
                    } else if model.alerts.readings[id] != nil {
                        Button("Desativar aviso de ecoponto sem dados") { model.alerts.disable(id) }
                    }
                }
                if model.favouriteIDs.isEmpty { Text("Guarda um ecoponto com leituras para receber avisos.") }
            } header: {
                Text("Avisos de espaço")
            } footer: {
                Text("Recebes um aviso quando uma nova leitura passa de 90 % ou mais para menos de 90 %. A atualização depende da fonte e do iOS. Não é em tempo real.")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Lembretes")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let reminder = model.alerts.reminder { date = reminder } }
    }

    private func save(_ action: () async throws -> Void) async {
        error = nil
        do { try await action() }
        catch is RecyclingAlerts.PermissionDenied { error = "Ativa as notificações da Reciclar nas Definições." }
        catch { self.error = "Não foi possível guardar. Tenta novamente." }
    }
}
