import SwiftUI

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

private func robotRole(_ k: AgentKind) -> RobotRole {
    switch k {
    case .scout: .scout
    case .coder: .coder
    case .other: .other
    }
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
    @State private var selectedID: String?
    @State private var focus: Focus?

    private var session: AgentSession? {
        sessions.first { $0.id == selectedID } ?? sessions.first
    }

    var body: some View {
        Group {
            if !hasAccess {
                noAccess
            } else if let session {
                VStack(alignment: .leading, spacing: 4) {
                    topBar(session)
                    detailArea(session)
                }
            } else {
                EmptyHint(icon: "person.3", title: "Нет сессий Claude Code за последние 6 часов")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 190, alignment: .topLeading)
        .onChange(of: selectedID) { _, _ in focus = nil }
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

    private func topBar(_ session: AgentSession) -> some View {
        let running = session.agents.filter { $0.status == .running }.count
        let done = session.agents.filter { $0.status == .finished }.count
        let total = session.tokens.total + session.agents.reduce(0) { $0 + $1.tokens.total }
        var parts = [formatTokens(total) + " ток."]
        if running > 0 { parts.append("\(running) \(running == 1 ? "работает" : "работают")") }
        if done > 0 { parts.append("\(done) \(done == 1 ? "готов" : "готово")") }
        return HStack(spacing: 8) {
            HScroll {
                HStack(spacing: 3) {
                    ForEach(sessions) { s in
                        SessionChip(session: s, selected: s.id == session.id, animate: visible) {
                            selectedID = s.id
                        }
                    }
                }
            }
            Text(parts.joined(separator: " · "))
                .font(.system(size: 9)).foregroundStyle(Theme.secondary).lineLimit(1)
                .fixedSize()
        }
        .frame(height: 20)
    }

    // MARK: Сцена / детали

    @ViewBuilder
    private func detailArea(_ session: AgentSession) -> some View {
        switch focus {
        case .agent(let id):
            if let a = session.agents.first(where: { $0.id == id }) {
                DetailView(title: a.title, model: a.model, status: a.status, tokens: a.tokens,
                           steps: a.steps, summary: nil) { focus = nil }
            } else {
                scene(session)
            }
        case .boss:
            DetailView(title: session.title ?? session.projectName, model: session.model,
                       status: session.isActive ? .running : .finished, tokens: session.tokens,
                       steps: [], summary: session.currentAction) { focus = nil }
        case nil:
            scene(session)
        }
    }

    private func sorted(_ list: [AgentInfo]) -> [AgentInfo] {
        list.sorted { a, b in
            if (a.status == .running) != (b.status == .running) { return a.status == .running }
            return (a.startedAt ?? .distantPast) < (b.startedAt ?? .distantPast)
        }
    }

    private func rail(_ zones: [Zone], avail: CGFloat, weights: [CGFloat], sum: CGFloat, bossW: CGFloat,
                      gap: CGFloat, bossSize: CGFloat, height: CGFloat) -> SceneRail {
        let zoneAvail = avail - 6 * CGFloat(zones.count - 1)
        var x = bossW + gap
        var spurs: [SceneSpur] = []
        for (i, z) in zones.enumerated() {
            let w = max(84, zoneAvail * weights[i] / sum)
            spurs.append(SceneSpur(id: z.title, role: z.role, running: z.hasRunning, x: x + w / 2))
            x += w + 6
        }
        return SceneRail(start: CGPoint(x: (bossW + bossSize) / 2, y: height - 18 - bossSize / 2),
                         railY: height - 5, spurTop: height - 14, spurs: spurs)
    }

    private func scene(_ session: AgentSession) -> some View {
        var zones: [Zone] = [
            Zone(title: "РАЗВЕДКА", role: .scout, agents: sorted(session.agents.filter { $0.kind == .scout })),
            Zone(title: "КОД", role: .coder, agents: sorted(session.agents.filter { $0.kind == .coder })),
        ]
        let others = sorted(session.agents.filter { $0.kind == .other })
        if !others.isEmpty { zones.append(Zone(title: "ПРОЧИЕ", role: .other, agents: others)) }
        let hasRunning = session.agents.contains { $0.status == .running }
        let bossActivity: RobotActivity =
            hasRunning ? .delegating : (session.isActive && session.currentAction == nil ? .thinking : (session.isActive ? .thinking : .waiting))
        let count = session.agents.count
        let robot: CGFloat = count <= 4 ? 44 : (count <= 7 ? 36 : 30)
        let bossSize: CGFloat = count <= 4 ? 64 : (count <= 7 ? 56 : 48)
        let bossW: CGFloat = 96
        let gap: CGFloat = 26

        return GeometryReader { geo in
            let avail = geo.size.width - bossW - gap
            let weights = zones.map { CGFloat(max($0.agents.count, 1)) }
            let sum = weights.reduce(0, +)
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(Theme.faint).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 0)
                if !session.agents.isEmpty {
                    SceneLines(rail: rail(zones, avail: avail, weights: weights, sum: sum, bossW: bossW,
                                          gap: gap, bossSize: bossSize, height: geo.size.height),
                               animate: visible)
                }
                HStack(alignment: .bottom, spacing: gap) {
                    BossStation(session: session, activity: bossActivity, size: bossSize, animate: visible) { focus = .boss }
                        .frame(width: bossW)
                    if session.agents.isEmpty {
                        Text("Босс работает один")
                            .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(Array(zones.enumerated()), id: \.element.title) { i, z in
                                ZoneView(zone: z, robot: robot, bigTeam: count >= 8, animate: visible) { focus = .agent($0) }
                                    .frame(width: max(84, (avail - 6 * CGFloat(zones.count - 1)) * weights[i] / sum))
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
                .padding(.bottom, 2)
            }
            .animation(.easeOut(duration: 0.25), value: session.agents.map(\.id))
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Сцена

private struct NoScrollKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Только для превью-рендера: ScrollView не рисуется в ImageRenderer.
    var agentsNoScroll: Bool {
        get { self[NoScrollKey.self] }
        set { self[NoScrollKey.self] = newValue }
    }
}

private struct HScroll<Content: View>: View {
    @Environment(\.agentsNoScroll) var noScroll
    @ViewBuilder let content: Content
    var body: some View {
        if noScroll { Color.clear.overlay(alignment: .leading) { content.fixedSize() }.clipped() }
        else { ScrollView(.horizontal) { content }.scrollIndicators(.hidden) }
    }
}

private struct Zone {
    let title: String
    let role: RobotRole
    let agents: [AgentInfo]
    var hasRunning: Bool { agents.contains { $0.status == .running } }
}

/// Кривые от босса к зонам и бегущие по ним точки.
/// Отвод рельса к зоне: x отвода, верх отвода (нижний край «ковра»).
private struct SceneSpur: Identifiable {
    let id: String
    let role: RobotRole
    let running: Bool
    let x: CGFloat
}

private struct SceneRail {
    let start: CGPoint   // правый край робота-босса
    let railY: CGFloat
    let spurTop: CGFloat
    let spurs: [SceneSpur]

    /// Ломаная от босса вдоль рельса до отвода и вверх (для бегущих точек).
    func route(to spur: SceneSpur) -> [CGPoint] {
        var pts: [CGPoint] = []
        let end = CGPoint(x: start.x + 22, y: railY)
        let c1 = CGPoint(x: start.x + 16, y: start.y), c2 = CGPoint(x: end.x, y: end.y - 14)
        for i in 0...12 {
            let t = CGFloat(i) / 12, u = 1 - t
            pts.append(CGPoint(x: u*u*u*start.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*end.x,
                               y: u*u*u*start.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*end.y))
        }
        pts.append(CGPoint(x: spur.x, y: railY))
        pts.append(CGPoint(x: spur.x, y: spurTop))
        return pts
    }

    var railPath: Path {
        var p = Path()
        guard let last = spurs.last else { return p }
        let pts = route(to: last)
        p.move(to: pts[0])
        for q in pts.dropLast() { p.addLine(to: q) }
        return p
    }
}

private func along(_ pts: [CGPoint], _ t: CGFloat) -> CGPoint {
    var lens: [CGFloat] = []
    var total: CGFloat = 0
    for i in 1..<pts.count {
        total += hypot(pts[i].x - pts[i-1].x, pts[i].y - pts[i-1].y)
        lens.append(total)
    }
    var d = t * total
    var prev: CGFloat = 0
    for i in 1..<pts.count {
        let seg = lens[i-1] - prev
        if d <= seg || i == pts.count - 1 {
            let k = seg > 0 ? min(1, d / seg) : 0
            return CGPoint(x: pts[i-1].x + (pts[i].x - pts[i-1].x) * k, y: pts[i-1].y + (pts[i].y - pts[i-1].y) * k)
        }
        d -= seg
        prev = lens[i-1]
    }
    return pts[0]
}

private struct SceneLines: View {
    let rail: SceneRail
    let animate: Bool

    var body: some View {
        // 30 кадров/с, как у роботов: на ProMotion без ограничения было бы до 120 — зря тратит батарею.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { tl in
            let time = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                rail.railPath.stroke(Theme.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                ForEach(rail.spurs) { sp in
                    Path { p in
                        p.move(to: CGPoint(x: sp.x, y: rail.railY))
                        p.addLine(to: CGPoint(x: sp.x, y: rail.spurTop))
                    }
                    .stroke(sp.role.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    Circle().fill(sp.role.accent).frame(width: 4, height: 4).position(x: sp.x, y: rail.spurTop)
                    if sp.running && animate {
                        let pts = rail.route(to: sp)
                        ForEach(0..<3, id: \.self) { i in
                            let t = CGFloat((time * 0.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                            Circle().fill(sp.role.accent).frame(width: 4, height: 4).position(along(pts, t))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct BossStation: View {
    let session: AgentSession
    let activity: RobotActivity
    let size: CGFloat
    let animate: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            if let a = session.currentAction {
                Bubble(text: a, maxWidth: 96)
            }
            RobotView(role: .boss, activity: activity, size: size, animate: animate)
            Text("Босс · \(AgentModelName.short(session.model))")
                .font(.system(size: 9, weight: .medium)).lineLimit(1).truncationMode(.tail)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }
}

private struct Bubble: View {
    let text: String
    let maxWidth: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 8)).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .frame(maxWidth: maxWidth)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.hover))
            Triangle().fill(Theme.hover).frame(width: 6, height: 3)
        }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ZoneView: View {
    let zone: Zone
    let robot: CGFloat
    let bigTeam: Bool
    let animate: Bool
    let onTap: (String) -> Void

    private var lastRunningID: String? { zone.agents.last { $0.status == .running }?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(zone.title)
                .font(.system(size: 9, weight: .semibold)).kerning(0.8)
                .foregroundStyle(zone.role.accent)
                .padding(.leading, 8).padding(.top, 4)
            HScroll {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(zone.agents) { a in
                        AgentCell(agent: a, role: zone.role, size: robot,
                                  showBubble: !bigTeam || a.id == lastRunningID, animate: animate) { onTap(a.id) }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 4)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .mask(
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                       .init(color: .black, location: 0.95), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            )
        }
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(zone.role.accent.opacity(0.06)))
    }
}

private struct AgentCell: View {
    let agent: AgentInfo
    let role: RobotRole
    let size: CGFloat
    let showBubble: Bool
    let animate: Bool
    let action: () -> Void
    @State private var hover = false

    private var width: CGFloat { size + 28 }

    var body: some View {
        VStack(spacing: 1) {
            if showBubble, agent.status == .running, let a = agent.currentAction {
                Bubble(text: a, maxWidth: width)
            }
            RobotView(role: role, activity: RobotActivity(stepIcon: agent.steps.last?.icon, status: agent.status),
                      size: size, animate: animate)
            Text(agent.title).font(.system(size: 9)).lineLimit(1).truncationMode(.tail)
            if size > 30 {
                Text(agent.status == .finished
                     ? "✓ \(formatTokens(agent.tokens.total))"
                     : AgentModelName.short(agent.model))
                    .font(.system(size: 8)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .frame(width: width)
        .padding(.bottom, 2)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Theme.faint : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: action)
    }
}

private struct SessionChip: View {
    let session: AgentSession
    let selected: Bool
    let animate: Bool
    let action: () -> Void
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
        }
        .padding(.horizontal, 8).frame(height: 20)
        .background(Capsule().fill(selected ? Theme.hover : hover ? Theme.faint : .clear))
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .onTapGesture(perform: action)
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
