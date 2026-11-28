import AppKit
import EventKit

struct CalEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: NSColor?
}

/// Календарь на месяц: чтение событий и добавление новых. Данные не покидают Mac.
final class CalendarService: ObservableObject {
    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access
    /// Первое число показываемого месяца.
    @Published private(set) var month: Date
    @Published var selectedDay: Date
    @Published private(set) var byDay: [Date: [CalEvent]] = [:]
    @Published private(set) var error: String?

    private let store = EKEventStore()
    private let cal = Calendar.current

    init() {
        access = Self.currentAccess()
        let today = Calendar.current.startOfDay(for: Date())
        selectedDay = today
        month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: today)) ?? today
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .unknown
        default: .denied
        }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { _, _ in
            DispatchQueue.main.async {
                self.access = Self.currentAccess()
                self.refresh()
            }
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func shiftMonth(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month) ?? month
        refresh()
    }

    func goToday() {
        selectedDay = cal.startOfDay(for: Date())
        month = cal.date(from: cal.dateComponents([.year, .month], from: selectedDay)) ?? month
        refresh()
    }

    func events(on day: Date) -> [CalEvent] { byDay[cal.startOfDay(for: day)] ?? [] }

    func refresh() {
        access = Self.currentAccess()
        guard access == .granted else { byDay = [:]; return }
        guard let end = cal.date(byAdding: .month, value: 1, to: month) else { return }
        let predicate = store.predicateForEvents(withStart: month, end: end, calendars: nil)
        var map: [Date: [CalEvent]] = [:]
        for e in store.events(matching: predicate) {
            let item = CalEvent(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Без названия",
                                start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, color: e.calendar?.color)
            // Многодневное событие показываем в каждом его дне (в пределах месяца).
            var day = cal.startOfDay(for: max(e.startDate, month))
            let last = min(e.endDate.addingTimeInterval(-1), end.addingTimeInterval(-1))
            while day <= last {
                map[day, default: []].append(item)
                guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        for key in map.keys { map[key]?.sort { $0.start < $1.start } }
        byDay = map
    }

    @discardableResult
    func addEvent(title: String, start: Date, minutes: Int) -> Bool {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let calendar = store.defaultCalendarForNewEvents else {
            error = "Нет календаря для новых событий"
            return false
        }
        let e = EKEvent(eventStore: store)
        e.title = title
        e.startDate = start
        e.endDate = start.addingTimeInterval(TimeInterval(minutes * 60))
        e.calendar = calendar
        do {
            try store.save(e, span: .thisEvent, commit: true)
            error = nil
            refresh()
            return true
        } catch {
            self.error = "Не удалось сохранить событие"
            return false
        }
    }
}
