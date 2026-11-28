import AppKit

/// Читает обезличенный журнал хуков ~/.claude/agent-activity (только чтение) и публикует
/// живое дерево «сессия → агенты». Доступ к папке — через security-scoped bookmark.
final class AgentsService: ObservableObject {
    @Published private(set) var hasAccess = false
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var lastError: String?

    private let bookmarkKey = "agentActivityBookmark"
    private let queue = DispatchQueue(label: "app.notchius.agents.parser", qos: .utility)
    private var parser = AgentsParser()          // только на queue
    private var folder: URL?                     // только на main
    private var timer: Timer?
    private var visible = false
    private var scanning = false
    private var generation = 0                   // отсекает устаревшие результаты после forgetFolder

    init() {
        // Старый доступ ко всей ~/.claude больше не нужен.
        UserDefaults.standard.removeObject(forKey: "claudeFolderBookmark")
        restore()
    }

    // MARK: - Доступ к папке

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку agent-activity, чтобы Notchius видел работу агентов (без истории сессий)"
        panel.directoryURL = URL(fileURLWithPath: Self.realHome).appendingPathComponent(".claude/agent-activity", isDirectory: true)
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        guard url.lastPathComponent == "agent-activity" else {
            lastError = "Выберите именно папку agent-activity"
            return
        }
        guard let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                               includingResourceValuesForKeys: nil, relativeTo: nil) else {
            lastError = "Не удалось сохранить доступ к папке"
            return
        }
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        start(url)
    }

    func forgetFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        stopTimer()
        folder?.stopAccessingSecurityScopedResource()
        folder = nil
        generation += 1
        queue.async { [weak self] in self?.parser = AgentsParser() }
        hasAccess = false
        sessions = []
        lastError = nil
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible {
            guard folder != nil else { return }
            refresh()
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else {
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
            return
        }
        start(url)
        if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                    includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
    }

    private func start(_ url: URL) {
        stopTimer()
        folder?.stopAccessingSecurityScopedResource()
        folder = nil
        guard url.startAccessingSecurityScopedResource() else {
            lastError = "Нет доступа к папке agent-activity"
            hasAccess = false
            return
        }
        folder = url
        generation += 1
        queue.async { [weak self] in self?.parser = AgentsParser() }
        hasAccess = true
        lastError = nil
        if visible {
            refresh()
            startTimer()
        }
    }

    // MARK: - Опрос

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard visible, let folder, !scanning else { return }
        scanning = true
        let gen = generation
        let projects = folder
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.parser.scan(folder: projects, now: Date())
            DispatchQueue.main.async {
                self.scanning = false
                guard gen == self.generation, self.folder != nil else { return }
                if let result {
                    if result != self.sessions { self.sessions = result }
                    if self.lastError != nil { self.lastError = nil }
                } else {
                    let msg = "Не удалось прочитать папку agent-activity"
                    if self.lastError != msg { self.lastError = msg }
                }
            }
        }
    }

    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    /// Разовый разбор без кэша (для проверок и тестов).
    static func parse(folderURL: URL, now: Date = Date()) -> [AgentSession] {
        AgentsParser().scan(folder: folderURL, now: now) ?? []
    }
}

// MARK: - Парсер

private struct AgentAcc {
    var type = ""
    var title: String?
    var aliasModel: String?
    var fullModel: String?
    var tokens = TokenUsage()
    var startedAt: Date?
    var lastTime: Date?
    var lastKind = ""            // start / tool / stop
    var lastLabel: String?
    var steps: [AgentStep] = []
}

/// Накопленное состояние одного файла журнала.
private struct LogState {
    var offset: UInt64 = 0
    var line = 0
    var sessionId: String?
    var project = ""
    var model: String?
    var tokens = TokenUsage()
    var lastTime: Date?
    var bossAction: String?      // последний tool босса, пока не было turn_end
    var agents: [String: AgentAcc] = [:]
    var order: [String] = []
}

final class AgentsParser {
    private var states: [String: LogState] = [:]
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let iso = ISO8601DateFormatter()

    private let maxAge: TimeInterval = 6 * 3600
    private let maxSessions = 12
    private let maxSteps = 40

    /// nil — не удалось прочитать папку.
    func scan(folder: URL, now: Date) -> [AgentSession]? {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }

        var candidates: [(url: URL, mtime: Date)] = []
        for f in files where f.pathExtension == "jsonl" {
            guard let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                  now.timeIntervalSince(m) < maxAge else { continue }
            candidates.append((f, m))
        }
        candidates.sort { $0.mtime > $1.mtime }
        candidates = Array(candidates.prefix(maxSessions))

        var seen: Set<String> = []
        var result: [AgentSession] = []
        for c in candidates {
            seen.insert(c.url.path)
            advance(path: c.url.path)
            guard let st = states[c.url.path] else { continue }
            let sessionId = st.sessionId ?? c.url.deletingPathExtension().lastPathComponent

            var agents: [AgentInfo] = []
            for id in st.order {
                guard let a = st.agents[id] else { continue }
                agents.append(makeAgent(id: id, acc: a, now: now))
            }
            agents.sort { ($0.startedAt ?? .distantFuture) < ($1.startedAt ?? .distantFuture) }

            let last = st.lastTime ?? c.mtime
            let active = agents.contains { $0.status == .running } || now.timeIntervalSince(last) < 60
            result.append(AgentSession(
                id: sessionId,
                projectName: st.project,
                projectPath: "",
                title: nil,
                model: st.model,
                isActive: active,
                lastActivity: last,
                currentAction: st.bossAction,
                tokens: st.tokens,
                agents: agents))
        }
        for key in states.keys where !seen.contains(key) { states[key] = nil }

        result.sort {
            if $0.isActive != $1.isActive { return $0.isActive }
            return $0.lastActivity > $1.lastActivity
        }
        return result
    }

    // MARK: Сборка

    private func makeAgent(id: String, acc a: AgentAcc, now: Date) -> AgentInfo {
        let fresh = a.lastTime.map { now.timeIntervalSince($0) < 120 } ?? false
        let status: AgentStatus
        if a.lastKind == "stop" { status = .finished }
        else if fresh { status = .running }
        else { status = .idle }

        let model = a.fullModel ?? a.aliasModel.map { $0.hasPrefix("claude-") ? $0 : "claude-\($0)" }
        let m = (model ?? "").lowercased()
        let kind: AgentKind
        if a.type == "boss-scout" { kind = .scout }
        else if a.type == "boss-coder" { kind = .coder }
        else if m.contains("haiku") { kind = .scout }
        else if m.contains("sonnet") { kind = .coder }
        else { kind = .other }

        return AgentInfo(
            id: id, kind: kind, agentType: a.type, title: Self.cleanTitle(a.title) ?? a.type, model: model, status: status,
            startedAt: a.startedAt, lastActivity: a.lastTime,
            currentAction: status == .running ? a.lastLabel : nil,
            tokens: a.tokens, steps: a.steps, parentAgentId: nil)
    }

    /// «🔍 Haiku · API валют» → «API валют»: модель и ветка и так видны на сцене.
    static func cleanTitle(_ t: String?) -> String? {
        guard let t, !t.isEmpty else { return nil }
        guard let r = t.range(of: " · ") else { return t }
        let prefix = t[t.startIndex..<r.lowerBound].lowercased()
        let short = prefix.count <= 16
        let looksLikeTag = ["haiku", "sonnet", "opus", "fable", "🔍", "💻"].contains { prefix.contains($0) }
        let rest = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        return short && looksLikeTag && !rest.isEmpty ? rest : t
    }

    // MARK: Инкрементальное чтение

    private func advance(path: String) {
        var st = states[path] ?? LogState()
        defer { states[path] = st }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return }
        if size < st.offset { st = LogState() }
        if size == st.offset { return }
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        let data: Data
        do {
            try h.seek(toOffset: st.offset)
            data = try h.read(upToCount: Int(size - st.offset)) ?? Data()
        } catch { return }
        guard let lastNL = data.lastIndex(of: 0x0A) else { return }   // неполная строка — на следующий раз
        let complete = data[data.startIndex...lastNL]
        st.offset += UInt64(complete.count)
        for line in complete.split(separator: 0x0A, omittingEmptySubsequences: true) {
            st.line += 1
            process(line: Data(line), into: &st)
        }
    }

    private func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }

    private func usage(_ o: Any?) -> TokenUsage? {
        guard let u = o as? [String: Any] else { return nil }
        return TokenUsage(input: (u["in"] as? Int) ?? 0, cacheWrite: (u["cw"] as? Int) ?? 0,
                          cacheRead: (u["cr"] as? Int) ?? 0, output: (u["out"] as? Int) ?? 0)
    }

    private func process(line: Data, into st: inout LogState) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let e = obj["e"] as? String, let time = date(obj["t"] as? String) else { return }
        let sid = obj["s"] as? String
        if st.sessionId == nil { st.sessionId = sid }
        if let p = obj["p"] as? String, !p.isEmpty { st.project = p }
        let agentId = obj["a"] as? String
        let str = { (k: String) -> String? in
            if let s = obj[k] as? String, !s.isEmpty { return s } else { return nil }
        }

        switch e {
        case "session_start":
            if let m = str("model") { st.model = m }
        case "turn_end":
            if let m = str("model") { st.model = m }
            if let t = usage(obj["tokens"]) { st.tokens = t }
            st.bossAction = nil
        case "agent_start":
            guard let id = agentId else { return }
            var a = touch(&st, id)
            a.type = str("type") ?? a.type
            if let t = str("title") { a.title = t }
            if let m = str("model") { a.aliasModel = m }
            if a.startedAt == nil { a.startedAt = time }
            a.lastTime = time
            a.lastKind = "start"
            a.lastLabel = nil
            st.agents[id] = a
        case "agent_stop":
            guard let id = agentId else { return }
            var a = touch(&st, id)
            if let t = str("type") { a.type = t }
            if let t = str("title") { a.title = t }
            if let m = str("model") { a.fullModel = m }
            if let t = usage(obj["tokens"]) { a.tokens = t }
            a.lastTime = time
            a.lastKind = "stop"
            st.agents[id] = a
        case "tool":
            let tool = str("tool") ?? "tool"
            let label = str("label") ?? tool
            if let id = agentId {
                var a = touch(&st, id)
                if a.startedAt == nil { a.startedAt = time }
                a.lastTime = time
                a.lastKind = "tool"
                a.lastLabel = label
                a.steps.append(AgentStep(id: "\(sid ?? "s")-\(st.line)", time: time,
                                         icon: icon(tool), text: label))
                if a.steps.count > maxSteps { a.steps.removeFirst(a.steps.count - maxSteps) }
                st.agents[id] = a
            } else {
                st.bossAction = label
            }
        default:
            break
        }
        if st.lastTime == nil || time > st.lastTime! { st.lastTime = time }
    }

    private func touch(_ st: inout LogState, _ id: String) -> AgentAcc {
        if let a = st.agents[id] { return a }
        st.order.append(id)
        return AgentAcc()
    }

    private func icon(_ tool: String) -> String {
        switch tool {
        case "Bash": return "terminal"
        case "Write": return "doc.text"
        case "Edit": return "pencil"
        case "Read": return "doc"
        case "Grep", "Glob", "WebSearch": return "magnifyingglass"
        case "WebFetch": return "globe"
        case "Agent": return "person.2"
        case "SendMessage": return "paperplane"
        case "Skill": return "sparkles"
        case "SubagentHandback": return "checkmark.seal"
        default: return "wrench"
        }
    }
}
