import Foundation

// Общие типы вкладки «Агенты». Контракт между AgentsService (данные) и AgentsView (UI).
// Источник данных — логи Claude Code в ~/.claude/projects (только чтение).

/// Ветка дерева, в которую попадает агент.
enum AgentKind: String {
    case scout   // разведчик: boss-scout или модель Haiku
    case coder   // кодер: boss-coder или модель Sonnet
    case other   // всё остальное (Explore, web-fetch, general-purpose, Opus-агенты…)
}

enum AgentStatus: String {
    case running   // работает прямо сейчас
    case finished  // закончил (meta.finished, task-notification или SubagentHandback)
    case idle      // не закончил, но давно (> 2 мин) ничего не пишет
}

struct TokenUsage: Equatable {
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    var output = 0
    var total: Int { input + cacheWrite + cacheRead + output }
}

/// Один шаг в ленте агента или сессии: вызов инструмента или реплика.
struct AgentStep: Identifiable, Equatable {
    let id: String          // уникален в пределах ленты (например, id блока tool_use)
    let time: Date
    let icon: String        // SF Symbol: terminal, doc.text, pencil, magnifyingglass, globe, person.2, text.bubble…
    let text: String        // короткая подпись, до ~120 символов: «Write app.js», «WebSearch: курсы валют API»
}

struct AgentInfo: Identifiable, Equatable {
    let id: String              // agentId (суффикс файла agent-<id>.jsonl)
    var kind: AgentKind
    var agentType: String       // meta.agentType: boss-scout, boss-coder, Explore…
    var title: String           // meta.description без префикса вида «🔍 Haiku · »
    var model: String?          // последний message.model, напр. claude-haiku-5-5
    var status: AgentStatus
    var startedAt: Date?
    var lastActivity: Date?
    var currentAction: String?  // подпись последнего tool_use, пока running
    var tokens = TokenUsage()
    var steps: [AgentStep] = [] // последние ≤ 40 шагов, по времени
    var parentAgentId: String?  // если агента запустил другой агент (spawnDepth 2)
}

struct AgentSession: Identifiable, Equatable {
    let id: String              // sessionId
    var projectName: String     // последний компонент cwd, напр. «Skill Creator»
    var projectPath: String     // cwd первой записи
    var title: String?          // custom-title.json, если есть
    var model: String?          // модель босса (последний message.model основного лога)
    var isActive: Bool          // есть running-агент или лог менялся < 60 с назад
    var lastActivity: Date
    var currentAction: String?  // последнее действие босса
    var tokens = TokenUsage()   // токены босса (без агентов)
    var agents: [AgentInfo] = []
}

extension AgentModelName {
    /// «claude-sonnet-5-5» → «Sonnet 5.5»
    static func short(_ model: String?) -> String {
        guard let m = model, m.hasPrefix("claude-") else { return model ?? "—" }
        let parts = m.dropFirst("claude-".count).split(separator: "-")
        guard let family = parts.first else { return m }
        let version = parts.dropFirst().joined(separator: ".")
        return family.prefix(1).uppercased() + family.dropFirst() + (version.isEmpty ? "" : " " + version)
    }
}

enum AgentModelName {}
