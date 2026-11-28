import AppKit
import EventKit

struct TaskItem: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
}

/// Задачи = системные «Напоминания» (синхронизируются с iPhone через iCloud).
final class RemindersService: ObservableObject {
    enum Access { case unknown, granted, denied }

    enum Due: CaseIterable {
        case none, today, tomorrow

        var title: String {
            switch self {
            case .none: "Без срока"
            case .today: "Сегодня"
            case .tomorrow: "Завтра"
            }
        }
    }

    @Published private(set) var access: Access
    @Published private(set) var tasks: [TaskItem] = []
    @Published private(set) var error: String?

    private let store = EKEventStore()
    private var reminders: [String: EKReminder] = [:]

    init() {
        access = Self.currentAccess()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: .granted
        case .notDetermined: .unknown
        default: .denied
        }
    }

    func requestAccess() {
        store.requestFullAccessToReminders { _, _ in
            DispatchQueue.main.async {
                self.access = Self.currentAccess()
                self.refresh()
            }
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func openRemindersApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
    }

    func refresh() {
        access = Self.currentAccess()
        guard access == .granted else { tasks = []; return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] list in
            let sorted = (list ?? []).sorted { a, b in
                switch (a.dueDateComponents?.date, b.dueDateComponents?.date) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (a.creationDate ?? .distantPast) > (b.creationDate ?? .distantPast)
                }
            }.prefix(50)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reminders = Dictionary(sorted.map { ($0.calendarItemIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
                self.tasks = sorted.map {
                    TaskItem(id: $0.calendarItemIdentifier, title: $0.title ?? "", due: $0.dueDateComponents?.date)
                }
            }
        }
    }

    func add(_ title: String, due: Due) {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        guard let list = store.defaultCalendarForNewReminders() else {
            error = "Нет списка для новых напоминаний"
            return
        }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        let cal = Calendar.current
        switch due {
        case .none: break
        case .today: r.dueDateComponents = cal.dateComponents([.year, .month, .day], from: Date())
        case .tomorrow:
            r.dueDateComponents = cal.dateComponents([.year, .month, .day],
                                                     from: cal.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        }
        save(r)
    }

    func complete(_ task: TaskItem) {
        guard let r = reminders[task.id] else { return }
        r.isCompleted = true
        tasks.removeAll { $0.id == task.id }
        save(r)
    }

    func delete(_ task: TaskItem) {
        guard let r = reminders[task.id] else { return }
        tasks.removeAll { $0.id == task.id }
        do { try store.remove(r, commit: true); error = nil } catch { self.error = "Не удалось удалить" }
    }

    private func save(_ r: EKReminder) {
        do {
            try store.save(r, commit: true)
            error = nil
        } catch {
            self.error = "Не удалось сохранить в Напоминания"
        }
        refresh()
    }
}
