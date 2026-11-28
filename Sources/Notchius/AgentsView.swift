import SwiftUI
import UniformTypeIdentifiers

private let ruLocale = Locale(identifier: "ru_RU")

private func formatTokens(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = ruLocale
    f.minimumFractionDigits = 1
    f.maximumFractionDigits = 1
    if n < 1000 { return "\(n)" }
    if n < 1_000_000 { return (f.string(from: NSNumber(value: Double(n) / 1000)) ?? "\(n / 1000)") + " тыс." }
    return (f.string(from: NSNumber(value: Double(n) / 1_000_000)) ?? "\(n / 1_000_000)") + " млн"
}

private let timeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = ruLocale
    f.dateFormat = "HH:mm:ss"
    return f
}()

private func statusText(_ s: AgentStatus) -> String {
    switch s {
    case .running: "работает"
    case .idle: "не отвечает"
    case .finished: "готово"
    }
}

/// Выбор в правой части: босс или конкретный агент.
private enum Focus: Equatable {
    case boss
    case agent(String)
}


struct AgentsView: View {
    @EnvironmentObject var agents: AgentsService
    @EnvironmentObject var state: NotchState

    private var visible: Bool { state.isOpen && state.tab == .agents }

    var body: some View {
        AgentsContent(sessions: agents.sessions, hasAccess: agents.hasAccess, lastError: agents.lastError,
                      visible: visible, chooseFolder: { agents.chooseFolder() })
            .onAppear { agents.setVisible(visible) }
            .onDisappear { agents.setVisible(false) }
            .onChange(of: visible) { _, v in agents.setVisible(v) }
    }
}

struct AgentsContent: View {
    let sessions: [AgentSession]
    let hasAccess: Bool
    let lastError: String?
    let visible: Bool
    let chooseFolder: () -> Void
    @StateObject private var prefs = AgentSessionPrefs()
    @State private var selectedID: String?
    @State private var focus: Focus?
    @State private var draggingID: String?

    /// Сессии, где никто не работает дольше 30 минут, убираем сами — они только занимают место.
    private var recent: [AgentSession] {
        let limit = Date().addingTimeInterval(-30 * 60)
        return prefs.ordered(sessions).filter { $0.isActive || $0.lastActivity > limit }
    }
    private var shown: [AgentSession] { recent.filter { !prefs.isHidden($0) } }
    private var hiddenSessions: [AgentSession] { recent.filter { prefs.isHidden($0) } }

    private var session: AgentSession? {
        shown.first { $0.id == selectedID } ?? shown.first
    }

    var body: some View {
        Group {
            if !hasAccess {
                noAccess
            } else if recent.isEmpty {
                EmptyHint(icon: "person.3", title: "Нет активных сессий Claude Code за последние 30 минут")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    topBar(session)
                    if let session {
                        detailArea(session)
                    } else {
                        EmptyHint(icon: "eye.slash", title: "Все сессии скрыты")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: session?.id) { _, _ in focus = nil }
        .onAppear { prefs.cleanup(sessions) }
        .onChange(of: sessions) { _, s in prefs.cleanup(s) }
    }

    // MARK: Нет доступа

    private var noAccess: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield").font(.system(size: 20)).foregroundStyle(Theme.secondary)
            Text("Notchius не видит логи Claude Code").font(.system(size: 13, weight: .medium))
            Button("Дать доступ к журналу агентов") { chooseFolder() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 12).frame(height: 26)
                .background(Capsule().fill(Theme.hover))
            if let e = lastError {
                Text(e).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Верхняя строка

    private func topBar(_ session: AgentSession?) -> some View {
        var stats = ""
        if let session {
            let running = session.agents.filter { $0.status == .running }.count
            let done = session.agents.filter { $0.status == .finished }.count
            let total = session.tokens.total + session.agents.reduce(0) { $0 + $1.tokens.total }
            var parts = [formatTokens(total) + " ток."]
            if running > 0 { parts.append("\(running) \(running == 1 ? "работает" : "работают")") }
            if done > 0 { parts.append("\(done) \(done == 1 ? "готов" : "готово")") }
            stats = parts.joined(separator: " · ")
        }
        let hiddenList = hiddenSessions
        return HStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    ForEach(shown) { s in
                        SessionChip(session: s, selected: s.id == session?.id, animate: visible,
                                    action: { selectedID = s.id }, hide: { prefs.hide(s) })
                            .onDrag {
                                draggingID = s.id
                                return NSItemProvider(object: s.id as NSString)
                            }
                            .onDrop(of: [.plainText],
                                    delegate: ChipDropDelegate(target: s.id, dragging: $draggingID,
                                                               prefs: prefs, sessions: sessions))
                    }
                    if !hiddenList.isEmpty {
                        hiddenMenu(hiddenList)
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: shown.map(\.id))
            }
            .scrollIndicators(.hidden)
            Text(stats)
                .font(.system(size: 9)).foregroundStyle(Theme.secondary).lineLimit(1)
                .fixedSize()
        }
        .frame(height: 20)
    }

    private func hiddenMenu(_ list: [AgentSession]) -> some View {
        Menu {
            ForEach(list) { s in
                Button("Показать \(s.title ?? s.projectName)") { prefs.show(s) }
            }
            Divider()
            Button("Показать все") { prefs.showAll(list) }
        } label: {
            Text("Скрыто: \(list.count)").font(.system(size: 9)).foregroundStyle(Theme.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 6)
    }

    // MARK: Офис / детали

    private func office(_ session: AgentSession) -> some View {
        AgentsOffice(session: session, animate: visible,
                     onSelectAgent: { focus = .agent($0) }, onSelectBoss: { focus = .boss })
    }

    @ViewBuilder
    private func detailArea(_ session: AgentSession) -> some View {
        switch focus {
        case .agent(let id):
            if let a = session.agents.first(where: { $0.id == id }) {
                DetailView(title: a.title, model: a.model, status: a.status, tokens: a.tokens,
                           steps: a.steps, summary: nil) { focus = nil }
            } else {
                office(session)
            }
        case .boss:
            DetailView(title: session.title ?? session.projectName, model: session.model,
                       status: session.isActive ? .running : .finished, tokens: session.tokens,
                       steps: [], summary: session.currentAction) { focus = nil }
        case nil:
            office(session)
        }
    }
}

private struct ChipDropDelegate: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let prefs: AgentSessionPrefs
    let sessions: [AgentSession]

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        prefs.move(d, to: target, in: sessions)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

private struct SessionChip: View {
    let session: AgentSession
    let selected: Bool
    let animate: Bool
    let action: () -> Void
    let hide: () -> Void
    @State private var hover = false
    @State private var dim = false

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(session.isActive ? Color.green : Color.gray).frame(width: 6, height: 6)
                .opacity(session.isActive && animate && dim ? 0.3 : 1)
            Text(session.title ?? session.projectName)
                .font(.system(size: 10, weight: selected ? .semibold : .regular)).lineLimit(1)
            if !session.agents.isEmpty {
                Text("\(session.agents.count)").font(.system(size: 9)).foregroundStyle(Theme.secondary)
            }
            if hover {
                Button(action: hide) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 12, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Скрыть сессию")
            }
        }
        .padding(.horizontal, 8).frame(height: 20)
        .background(Capsule().fill(selected ? Theme.hover : hover ? Theme.faint : .clear))
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .onTapGesture(perform: action)
        .contextMenu { Button("Скрыть", action: hide) }
        .onAppear { pulse(session.isActive && animate) }
        .onChange(of: session.isActive && animate) { _, v in pulse(v) }
    }

    private func pulse(_ on: Bool) {
        if on {
            dim = false
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
        } else {
            withAnimation(.easeOut(duration: 0.15)) { dim = false }
        }
    }
}

private struct DetailView: View {
    let title: String
    let model: String?
    let status: AgentStatus
    let tokens: TokenUsage
    let steps: [AgentStep]
    let summary: String?
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: back) {
                    Text("‹ Назад").font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Capsule().fill(Theme.faint))
                }
                .buttonStyle(.plain)
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(AgentModelName.short(model))
                Text(statusText(status))
                Text("вход \(formatTokens(tokens.input)) · кеш \(formatTokens(tokens.cacheRead + tokens.cacheWrite)) · выход \(formatTokens(tokens.output))")
            }
            .font(.system(size: 9)).foregroundStyle(Theme.secondary).lineLimit(1)
            if let summary {
                Text(summary).font(.system(size: 10)).lineLimit(2)
            } else if steps.isEmpty {
                Text("Шагов пока нет").font(.system(size: 10)).foregroundStyle(Theme.secondary)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(steps) { st in
                                HStack(spacing: 6) {
                                    Image(systemName: st.icon).font(.system(size: 9))
                                        .foregroundStyle(Theme.secondary).frame(width: 12)
                                    Text(timeFormatter.string(from: st.time))
                                        .font(.system(size: 9).monospacedDigit()).foregroundStyle(Theme.secondary)
                                    Text(st.text).font(.system(size: 10)).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .id(st.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { if let l = steps.last { proxy.scrollTo(l.id, anchor: .bottom) } }
                    .onChange(of: steps.last?.id) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
