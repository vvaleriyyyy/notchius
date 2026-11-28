import Foundation

/// Какие сессии скрыты и в каком порядке показаны чипы (хранится в UserDefaults).
final class AgentSessionPrefs: ObservableObject {
    @Published private(set) var hidden: [String: Date]
    @Published private(set) var order: [String]

    private static let hiddenKey = "agentHiddenSessions"
    private static let orderKey = "agentSessionOrder"
    private static let maxAge: TimeInterval = 7 * 24 * 3600

    init() {
        let d = UserDefaults.standard
        let raw = d.dictionary(forKey: Self.hiddenKey) as? [String: Double] ?? [:]
        let limit = Date().addingTimeInterval(-Self.maxAge)
        hidden = raw.mapValues { Date(timeIntervalSince1970: $0) }.filter { $0.value > limit }
        order = d.stringArray(forKey: Self.orderKey) ?? []
    }

    /// Сессии в сохранённом порядке; новые (которых нет в порядке) — в начале, как пришли.
    func ordered(_ sessions: [AgentSession]) -> [AgentSession] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let fresh = sessions.filter { rank[$0.id] == nil }
        let known = sessions.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        return fresh + known
    }

    /// Скрыта ли сессия сейчас: новая активность после скрытия возвращает её сама.
    func isHidden(_ s: AgentSession) -> Bool {
        guard let at = hidden[s.id] else { return false }
        return s.lastActivity <= at
    }

    /// Убирает записи о сессиях, которые снова ожили, и старые записи.
    func cleanup(_ sessions: [AgentSession]) {
        let limit = Date().addingTimeInterval(-Self.maxAge)
        var next = hidden.filter { $0.value > limit }
        for s in sessions where next[s.id].map({ s.lastActivity > $0 }) == true { next[s.id] = nil }
        if next != hidden { hidden = next; saveHidden() }
    }

    func hide(_ s: AgentSession) {
        hidden[s.id] = Date()
        saveHidden()
    }

    func show(_ s: AgentSession) {
        hidden[s.id] = nil
        saveHidden()
    }

    func showAll(_ sessions: [AgentSession]) {
        for s in sessions { hidden[s.id] = nil }
        saveHidden()
    }

    /// Ставит `id` на место `target` и сохраняет порядок текущего списка.
    func move(_ id: String, to target: String, in sessions: [AgentSession]) {
        var ids = ordered(sessions).map(\.id)
        guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
        ids.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        order = Array(ids.prefix(50))
        UserDefaults.standard.set(order, forKey: Self.orderKey)
    }

    private func saveHidden() {
        UserDefaults.standard.set(hidden.mapValues { $0.timeIntervalSince1970 }, forKey: Self.hiddenKey)
    }
}
