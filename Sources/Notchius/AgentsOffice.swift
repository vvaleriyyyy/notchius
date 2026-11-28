import SwiftUI

/// Пиксельный офис: за столами сидят только работающие агенты сессии (и босс, пока сессия активна).
struct AgentsOffice: View {
    let session: AgentSession
    /// Панель видна — можно анимировать. false — статичная картинка без таймеров.
    let animate: Bool
    /// Клик по агенту — открыть его ленту (id из AgentInfo.id).
    var onSelectAgent: (String) -> Void = { _ in }
    /// Клик по боссу.
    var onSelectBoss: () -> Void = {}

    @State private var seatBook = SeatBook()
    @State private var hoverKey: String?
    @State private var cardKey: String?
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let m = Metrics(geo.size)
            let people = makePeople()
            let hit: (CGPoint) -> Person? = { p in
                people.last { m.rect($0.hit).contains(p) }
            }
            ZStack(alignment: .topLeading) {
                sceneLayer(m, people)
                if people.isEmpty {
                    Text("Сейчас никто не работает")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.4), in: Capsule())
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                if let key = cardKey, let person = people.first(where: { $0.actor.key == key }) {
                    card(for: person, m)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p):
                    let key = hit(p)?.actor.key
                    guard key != hoverKey else { return }
                    hoverKey = key
                    cardKey = nil
                    hoverTask?.cancel()
                    guard let key else { return }
                    hoverTask = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        if !Task.isCancelled { cardKey = key }
                    }
                case .ended:
                    hoverTask?.cancel()
                    hoverKey = nil
                    cardKey = nil
                }
            }
            .onTapGesture(coordinateSpace: .local) { p in
                guard let person = hit(p) else { return }
                if person.actor.isBoss {
                    onSelectBoss()
                } else if let id = person.actor.agent?.id {
                    onSelectAgent(id)
                }
            }
        }
        .onDisappear {
            hoverTask?.cancel()
            hoverKey = nil
            cardKey = nil
        }
    }

    @ViewBuilder
    private func sceneLayer(_ m: Metrics, _ people: [Person]) -> some View {
        if animate {
            TimelineView(.animation(minimumInterval: 1.0 / 8)) { tl in
                canvas(m, people, frame: Int(tl.date.timeIntervalSinceReferenceDate * 8), now: tl.date)
            }
        } else {
            canvas(m, people, frame: 0, now: Date())
        }
    }

    private func canvas(_ m: Metrics, _ people: [Person], frame: Int, now: Date) -> some View {
        Canvas { ctx, _ in
            var clipped = ctx
            clipped.clip(to: Path(roundedRect: m.scene, cornerRadius: 12))
            let painter = Painter(ctx: clipped, ox: m.scene.minX, oy: m.scene.minY, s: m.s)
            painter.drawScene(people: people, frame: frame, animate: animate, now: now)
            painter.drawLabels(people: people, scene: m.scene)
        }
        .background(OfficePal.panel)
    }

    // MARK: - Люди и места

    private func makePeople() -> [Person] {
        let running = session.agents
            .filter { $0.status == .running }
            .sorted { ($0.startedAt ?? .distantFuture, $0.id) < ($1.startedAt ?? .distantFuture, $1.id) }
        seatBook.assign(running.map(\.id))

        var result: [Person] = []
        if session.isActive {
            let model = session.model.map { AgentModelName.short($0) }
            let label = model.map { "\($0) · босс" } ?? "босс"
            let actor = Actor(key: "boss", agent: nil, isBoss: true, kind: .coder, seed: stableHash(session.id), label: label)
            result.append(Person(actor: actor, seat: -1))
        }
        for agent in running {
            guard let seat = seatBook.map[agent.id] else { continue }
            let role: String
            switch agent.kind {
            case .coder: role = "кодер"
            case .scout: role = "разведчик"
            case .other: role = agent.agentType.isEmpty ? "агент" : agent.agentType
            }
            let label = agent.model.map { "\(AgentModelName.short($0)) · \(role)" } ?? role
            let actor = Actor(key: agent.id, agent: agent, isBoss: false, kind: agent.kind, seed: stableHash(agent.id), label: label)
            result.append(Person(actor: actor, seat: seat))
        }
        return result
    }

    // MARK: - Карточка

    private func card(for person: Person, _ m: Metrics) -> some View {
        let actor = person.actor
        let title: String
        let action: String?
        let started: Date?
        let tokens: TokenUsage
        if let agent = actor.agent {
            title = agent.title
            action = agent.currentAction
            started = agent.startedAt
            tokens = agent.tokens
        } else {
            title = session.title ?? session.projectName
            action = session.currentAction
            started = nil
            tokens = session.tokens
        }
        let hasAction = !(action ?? "").isEmpty
        let width: CGFloat = 210
        let height: CGFloat = 20 + 15 * CGFloat(hasAction ? 4 : 3)
        let r = m.rect(person.hit)
        var x = r.maxX + 6
        if x + width > m.scene.maxX - 4 { x = r.minX - 6 - width }
        x = min(max(x, m.scene.minX + 4), m.scene.maxX - width - 4)
        let y = min(max(r.minY, m.scene.minY + 4), m.scene.maxY - height - 4)

        return VStack(alignment: .leading, spacing: 3) {
            Text(title.isEmpty ? actor.label : title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            if hasAction, let action {
                Text(action)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Text("\(started == nil ? "—" : officeDuration(since: started)) · \(officeTokens(tokens.total)) токенов")
                .font(.system(size: 10))
                .lineLimit(1)
            Text("вход \(officeTokens(tokens.input)) · кеш \(officeTokens(tokens.cacheRead + tokens.cacheWrite)) · выход \(officeTokens(tokens.output))")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(8)
        .frame(width: width, alignment: .leading)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.12)))
        .offset(x: x, y: y)
        .allowsHitTesting(false)
    }
}

// MARK: - Модель сцены

private let gridW = 150
private let gridH = 90
private let seatCount = 8
private let seatSpots: [(x: Int, y: Int)] = [
    (18, 30), (50, 30), (100, 30), (132, 30),
    (18, 60), (50, 60), (100, 60), (132, 60),
]
private let bossSpot = (x: 75, y: 16)
private let standSpots: [(x: Int, y: Int)] = [
    (64, 64), (86, 64), (62, 72), (88, 72), (66, 89), (84, 89),
]

private struct Actor {
    let key: String
    let agent: AgentInfo?
    let isBoss: Bool
    let kind: AgentKind
    let seed: Int
    let label: String
}

/// seat: -1 босс, 0..<8 стол, дальше стоят у кулера.
private struct Person {
    let actor: Actor
    let seat: Int

    var isStanding: Bool { seat >= seatCount }

    /// Центр по x и верх (для сидящих) либо «пол под ногами» (для стоящих).
    var pos: (x: Int, y: Int) {
        if actor.isBoss { return bossSpot }
        if seat < seatCount { return seatSpots[seat] }
        let i = seat - seatCount
        let base = standSpots[i % standSpots.count]
        return (base.x + (i / standSpots.count) * 6, base.y)
    }

    /// Область для наведения и клика, в пикселях арта.
    var hit: (x: Int, y: Int, w: Int, h: Int) {
        let p = pos
        if isStanding { return (p.x - 6, p.y - 18, 12, 18) }
        if actor.isBoss { return (p.x - 10, p.y + 9, 20, 19) }
        return (p.x - 9, p.y + 9, 18, 19)
    }
}

/// Стабильные места: уже севший агент не пересаживается, пока он в списке.
private final class SeatBook {
    var map: [String: Int] = [:]

    func assign(_ ids: [String]) {
        let live = Set(ids)
        map = map.filter { live.contains($0.key) }
        var used = Set(map.values)
        for id in ids where map[id] == nil {
            let pref = stableHash(id) % seatCount
            var chosen: Int?
            for k in 0..<seatCount {
                let c = (pref + k) % seatCount
                if !used.contains(c) { chosen = c; break }
            }
            if chosen == nil {
                var n = seatCount
                while used.contains(n) { n += 1 }
                chosen = n
            }
            map[id] = chosen
            used.insert(chosen!)
        }
    }
}

private struct Metrics {
    let s: CGFloat
    let scene: CGRect

    init(_ size: CGSize) {
        let fit = floor(min(size.width / CGFloat(gridW), size.height / CGFloat(gridH)))
        s = min(4, max(1, fit))
        let w = CGFloat(gridW) * s, h = CGFloat(gridH) * s
        scene = CGRect(x: floor((size.width - w) / 2), y: floor((size.height - h) / 2), width: w, height: h)
    }

    func rect(_ r: (x: Int, y: Int, w: Int, h: Int)) -> CGRect {
        CGRect(x: scene.minX + CGFloat(r.x) * s, y: scene.minY + CGFloat(r.y) * s,
               width: CGFloat(r.w) * s, height: CGFloat(r.h) * s)
    }
}

// MARK: - Цвета

private func hexColor(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
}

private enum OfficePal {
    static let panel = hexColor(0x101014)
    static let wall = hexColor(0x463c5e)
    static let wallStripe = hexColor(0x4d4266)
    static let wallDark = hexColor(0x2b2440)
    static let floorA = hexColor(0x8a6a4a)
    static let floorB = hexColor(0x7d5f42)
    static let floorSeam = hexColor(0x68503a)
    static let deskTop = hexColor(0xb98b5a)
    static let deskFront = hexColor(0x8f6540)
    static let monitor = hexColor(0x20222b)
    static let screenOff = hexColor(0x14161c)
    static let screenOn = hexColor(0x10243b)
    static let chair = hexColor(0x2c2f3a)
    static let wood = hexColor(0x4a3322)
    static let codeColors = [0x6fd3ff, 0xa3e635, 0xf0abfc, 0xfbbf24, 0x93c5fd].map { hexColor(UInt32($0)) }
    static let hair = [0x2b1b12, 0x5a3825, 0xa5702f, 0xd6b25a, 0x1c1c22, 0x8a3b2a].map { hexColor(UInt32($0)) }
    static let skin = [0xf1c9a5, 0xd9a47c, 0xa8744f, 0x7d5238].map { hexColor(UInt32($0)) }
    static let bookColors = [0xc0504d, 0x4f81bd, 0x9bbb59, 0xf0b14a, 0x8064a2, 0x4bacc6, 0xd9d2c0].map { hexColor(UInt32($0)) }

    static func shirt(_ a: Actor) -> (main: Color, shade: Color) {
        if a.isBoss { return (hexColor(0x2a2a36), hexColor(0x1d1d27)) }
        switch a.kind {
        case .coder: return (hexColor(0x3b6fd4), hexColor(0x2d58ae))
        case .scout: return (hexColor(0x3f9e5a), hexColor(0x2f7d46))
        case .other: return (hexColor(0x7a6d97), hexColor(0x5f5478))
        }
    }
}

/// Детерминированный хеш (в отличие от hashValue не меняется между запусками).
private func stableHash(_ s: String) -> Int {
    var h: UInt64 = 5381
    for b in s.utf8 { h = h &* 33 &+ UInt64(b) }
    return Int(h & 0x7fff_ffff)
}

private func mix(_ a: Int, _ b: Int) -> Int {
    var h = UInt64(truncatingIfNeeded: a) &* 2654435761 &+ UInt64(truncatingIfNeeded: b) &* 40503
    h ^= h >> 13
    h = h &* 0x5bd1e995
    h ^= h >> 15
    return Int(h & 0x7fff_ffff)
}

private func officeTokens(_ n: Int) -> String {
    if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
    if n >= 1000 { return String(format: "%.1fK", Double(n) / 1000) }
    return "\(n)"
}

private func officeDuration(since date: Date?) -> String {
    guard let date else { return "—" }
    let m = max(0, Int(Date().timeIntervalSince(date) / 60))
    if m < 1 { return "меньше минуты" }
    if m < 60 { return "\(m) мин" }
    return "\(m / 60) ч \(m % 60) мин"
}

// MARK: - Рисование

private struct Painter {
    let ctx: GraphicsContext
    let ox: CGFloat
    let oy: CGFloat
    let s: CGFloat

    func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Color) {
        let rect = CGRect(x: ox + CGFloat(x) * s, y: oy + CGFloat(y) * s, width: CGFloat(w) * s, height: CGFloat(h) * s)
        ctx.fill(Path(rect), with: .color(c), style: FillStyle(antialiased: false))
    }

    func sprite(_ rows: [String], _ pal: [Character: Color], _ x: Int, _ y: Int) {
        for (j, row) in rows.enumerated() {
            for (i, ch) in row.enumerated() {
                if let c = pal[ch] { r(x + i, y + j, 1, 1, c) }
            }
        }
    }

    func drawScene(people: [Person], frame: Int, animate: Bool, now: Date) {
        drawRoom(now: now)

        var bySeat: [Int: Person] = [:]
        for p in people where p.seat < seatCount { bySeat[p.seat] = p }

        let order = [-1] + Array(0..<seatCount)
        for seat in order {
            let person = bySeat[seat]
            let boss = seat == -1
            let spot = boss ? bossSpot : seatSpots[seat]
            drawDesk(cx: spot.x, y0: spot.y, boss: boss, person: person, frame: frame, animate: animate)
            if let person { drawSeated(person, cx: spot.x, y0: spot.y, frame: frame, animate: animate) }
        }

        let standing = people.filter(\.isStanding).sorted { $0.pos.y < $1.pos.y }
        for p in standing { drawStanding(p, frame: frame, animate: animate) }
    }

    // Комната и мебель

    func drawRoom(now: Date) {
        r(0, 0, gridW, 20, OfficePal.wall)
        for x in stride(from: 0, to: gridW, by: 8) { r(x, 0, 4, 20, OfficePal.wallStripe) }
        r(0, 20, gridW, 2, OfficePal.wallDark)

        for row in 0..<12 {
            let y = 22 + row * 6
            r(0, y, gridW, 6, row % 2 == 0 ? OfficePal.floorA : OfficePal.floorB)
            r(0, y, gridW, 1, OfficePal.floorSeam)
            var x = (row * 23) % 34
            while x < gridW { r(x, y, 1, 6, OfficePal.floorSeam); x += 34 }
        }

        bookshelf(4, 3)
        bookshelf(122, 3)
        clock(34, 4, now: now)
        clock(106, 4, now: now)
        plant(50, 8)
        plant(96, 8)
        plant(1, 76)
        plant(144, 76)

        // ковёр и диван
        r(54, 72, 42, 17, hexColor(0x6b5c9a))
        r(55, 73, 40, 15, hexColor(0x4a3f6b))
        sofa(58, 77)
        cooler(70, 46)
    }

    func bookshelf(_ x: Int, _ y: Int) {
        r(x, y, 24, 19, OfficePal.wood)
        r(x + 1, y + 1, 22, 17, hexColor(0x2e2018))
        for (row, bottom) in [y + 6, y + 12, y + 17].enumerated() {
            var bx = x + 2
            var i = 0
            while bx < x + 21 {
                let h = mix(i, row + x) % 2
                let w = 2 + mix(i + 7, row) % 2
                if bx + w > x + 22 { break }
                r(bx, bottom - 3 - h, w, 3 + h, OfficePal.bookColors[mix(i, row * 5 + x) % OfficePal.bookColors.count])
                bx += w + (mix(i, 3) % 3 == 0 ? 1 : 0)
                i += 1
            }
            r(x + 1, bottom, 22, 1, OfficePal.wood)
        }
    }

    func clock(_ x: Int, _ y: Int, now: Date) {
        let rows = [
            "..kkkkkk..", ".kwwwwwwk.", "kwwwwwwwwk", "kwwwwwwwwk", "kwwwwwwwwk",
            "kwwwwwwwwk", "kwwwwwwwwk", "kwwwwwwwwk", ".kwwwwwwk.", "..kkkkkk..",
        ]
        sprite(rows, ["k": hexColor(0x2a1f18), "w": hexColor(0xece6d6)], x, y)
        let cal = Calendar.current
        let hour = Double(cal.component(.hour, from: now) % 12) + Double(cal.component(.minute, from: now)) / 60
        let minute = Double(cal.component(.minute, from: now))
        func hand(_ angle: Double, _ len: Int, _ c: Color) {
            for k in 0...len {
                let px = 5 + Int((Double(k) * sin(angle)).rounded())
                let py = 5 - Int((Double(k) * cos(angle)).rounded())
                r(x + px, y + py, 1, 1, c)
            }
        }
        hand(hour / 12 * 2 * .pi, 2, hexColor(0x2a1f18))
        hand(minute / 60 * 2 * .pi, 3, hexColor(0xb03a2e))
    }

    func plant(_ x: Int, _ y: Int) {
        let rows = [
            "..g..g..", ".gGggGg.", "gGggggGg", ".gGggGg.", "gggGGggg", ".gGggGg.",
            "..gGGg..", "...gg...", "..pppp..", ".pPppPp.", ".pppppp.", "..pppp..",
        ]
        sprite(rows, ["g": hexColor(0x3f8f4a), "G": hexColor(0x2c6b38), "p": hexColor(0xb5653a), "P": hexColor(0x8f4a2a)], x, y)
    }

    func cooler(_ x: Int, _ y: Int) {
        let rows = [
            "..bbbbbb..", ".bBBBBBBb.", ".bBBBBBBb.", ".bBBBBBBb.", "..bbbbbb..",
            ".wwwwwwww.", ".wwwwwwww.", ".wrwwwwuw.", ".wwwwwwww.", ".wwwwwwww.",
            ".wwwwwwww.", ".wwwwwwww.", ".wwwwwwww.", "..ssssss..",
        ]
        sprite(rows, [
            "b": hexColor(0x9fd4f0), "B": hexColor(0xc9e8f8), "w": hexColor(0xdcdfe6),
            "r": hexColor(0xd9534f), "u": hexColor(0x4f8fd9), "s": hexColor(0xa0a4ae),
        ], x, y)
    }

    func sofa(_ x: Int, _ y: Int) {
        r(x, y, 34, 5, hexColor(0x6f2c3b))
        r(x + 3, y + 5, 28, 5, hexColor(0xa84a5c))
        r(x, y + 3, 4, 8, hexColor(0x8b3a4a))
        r(x + 30, y + 3, 4, 8, hexColor(0x8b3a4a))
        r(x + 3, y + 10, 28, 1, hexColor(0x8b3a4a))
        r(x + 1, y + 11, 2, 1, OfficePal.wood)
        r(x + 31, y + 11, 2, 1, OfficePal.wood)
    }

    // Стол с монитором

    func drawDesk(cx: Int, y0: Int, boss: Bool, person: Person?, frame: Int, animate: Bool) {
        let half = boss ? 16 : 13
        let mw = boss ? 18 : 14
        let on = person != nil

        r(cx - half + 1, y0 + 14, 2, 5, OfficePal.deskFront)
        r(cx + half - 3, y0 + 14, 2, 5, OfficePal.deskFront)

        r(cx - mw / 2, y0, mw, 8, OfficePal.monitor)
        r(cx - mw / 2 + 1, y0 + 1, mw - 2, 6, on ? OfficePal.screenOn : OfficePal.screenOff)
        r(cx - 2, y0 + 8, 4, 1, OfficePal.monitor)
        if let person {
            let t = frame / 2
            for row in 0..<6 {
                let cid = row + t
                guard cid % 2 == 0 else { continue }
                let seed = person.actor.seed
                let len = 3 + mix(cid, seed) % (mw - 7)
                let indent = mix(cid, seed + 1) % 3
                let col = OfficePal.codeColors[mix(cid, seed + 2) % OfficePal.codeColors.count]
                r(cx - mw / 2 + 2 + indent, y0 + 1 + row, min(len, mw - 4 - indent), 1, col)
            }
        } else {
            r(cx + mw / 2 - 3, y0 + 6, 1, 1, hexColor(0x3a3f4c))
        }

        r(cx - half, y0 + 8, half * 2, 4, OfficePal.deskTop)
        r(cx - half, y0 + 12, half * 2, 3, OfficePal.deskFront)
        r(cx - half + 2, y0 + 9, 4, 2, hexColor(0xe9e6df))
        r(cx + half - 5, y0 + 8, 2, 2, hexColor(0xe8e0d0))
        if boss { r(cx - 3, y0 + 12, 6, 1, hexColor(0xd4af37)) }

        if let person, person.actor.kind == .scout, !boss {
            let bob = animate ? (frame / 3) % 2 : 0
            let lx = cx + half - 10, ly = y0 + 4 + bob
            let glass = hexColor(0xcfe8ff)
            r(lx + 1, ly, 2, 1, glass)
            r(lx + 1, ly + 3, 2, 1, glass)
            r(lx, ly + 1, 1, 2, glass)
            r(lx + 3, ly + 1, 1, 2, glass)
            r(lx + 4, ly + 4, 2, 1, hexColor(0x6b4a2a))
        }
    }

    // Персонажи

    func drawSeated(_ person: Person, cx: Int, y0: Int, frame: Int, animate: Bool) {
        let a = person.actor
        let boss = a.isBoss
        let look = Look(seed: a.seed)
        let shirt = OfficePal.shirt(a)
        let bob = (animate && frame % 12 < 2) ? 1 : 0
        let lh = animate ? frame % 2 : 0
        let rh = animate ? (frame + 1) % 2 : 1
        let tw = boss ? 7 : 6   // полуширина торса

        r(cx - tw - 2, y0 + 16, tw * 2 + 4, 11, OfficePal.chair)
        r(cx - tw, y0 + 17, tw * 2, 9, shirt.main)
        r(cx - tw, y0 + 17, tw * 2, 1, Color.white.opacity(0.15))
        r(cx - tw - 2, y0 + 17, 2, 7, shirt.shade)
        r(cx + tw, y0 + 17, 2, 7, shirt.shade)
        if !boss {
            if a.kind == .scout {
                r(cx, y0 + 18, 1, 8, shirt.shade)
            } else {
                r(cx - 5, y0 + 17, 10, 2, shirt.shade)
            }
        }
        r(cx - tw - 2, y0 + 13 + lh, 2, 4, look.skin)
        r(cx + tw, y0 + 13 + rh, 2, 4, look.skin)

        r(cx - 1, y0 + 16, 2, 2, look.skin)
        let hy = y0 + 10 + bob
        if look.style == 1 {
            r(cx - 4, hy + 6, 8, 5, look.hair)
        }
        r(cx - 4, hy, 8, 7, look.hair)
        if look.style != 1 {
            r(cx - 5, hy + 4, 1, 2, look.skin)
            r(cx + 4, hy + 4, 1, 2, look.skin)
        }
        r(cx - 2, hy + 1, 3, 1, Color.white.opacity(0.18))
        if look.style == 2 { r(cx - 2, hy - 2, 4, 2, look.hair) }
        if boss { r(cx - 3, y0 + 17, 6, 1, hexColor(0xe8e8ee)) }
    }

    func drawStanding(_ person: Person, frame: Int, animate: Bool) {
        let a = person.actor
        let look = Look(seed: a.seed)
        let shirt = OfficePal.shirt(a)
        let x = person.pos.x, feet = person.pos.y
        let bob = animate ? (frame / 4 + a.seed) % 2 : 0

        r(x - 3, feet - 5, 2, 5, hexColor(0x30303c))
        r(x + 1, feet - 5, 2, 5, hexColor(0x30303c))
        r(x - 3, feet - 1, 2, 1, hexColor(0x15151a))
        r(x + 1, feet - 1, 2, 1, hexColor(0x15151a))
        r(x - 4, feet - 12, 8, 7, shirt.main)
        r(x - 6, feet - 12, 2, 6, shirt.shade)
        r(x + 4, feet - 12, 2, 6, shirt.shade)
        r(x - 6, feet - 6, 2, 1, look.skin)
        r(x + 4, feet - 6, 2, 1, look.skin)
        let hy = feet - 18 + bob
        r(x - 3, hy, 6, 6, look.skin)
        r(x - 3, hy, 6, 2, look.hair)
        r(x - 3, hy, 1, 4, look.hair)
        r(x + 2, hy, 1, 4, look.hair)
        r(x - 2, hy + 3, 1, 1, hexColor(0x20202a))
        r(x + 1, hy + 3, 1, 1, hexColor(0x20202a))
        if look.style == 2 { r(x - 1, hy - 1, 2, 1, look.hair) }
    }

    // Подписи

    func drawLabels(people: [Person], scene: CGRect) {
        for person in people {
            let p = person.pos
            let anchor = person.isStanding
                ? CGPoint(x: ox + CGFloat(p.x) * s, y: oy + CGFloat(p.y - 19) * s)
                : CGPoint(x: ox + CGFloat(p.x) * s, y: oy + CGFloat(p.y) * s - 2)
            // Модель сверху, роль под ней: узкая плашка не наезжает на соседей.
            let lines = person.actor.label.components(separatedBy: " · ")
            let resolved = lines.enumerated().map { i, line in
                ctx.resolve(Text(line).font(.system(size: 9, weight: i == 0 ? .semibold : .regular))
                    .foregroundColor(i == 0 ? .white : .white.opacity(0.75)))
            }
            let sizes = resolved.map { $0.measure(in: CGSize(width: 300, height: 40)) }
            let w = (sizes.map(\.width).max() ?? 0) + 10
            let lineH = sizes.map(\.height).max() ?? 11
            let h = lineH * CGFloat(lines.count) + 4
            var rect = CGRect(x: anchor.x - w / 2, y: anchor.y - h, width: w, height: h)
            rect.origin.x = min(max(rect.origin.x, scene.minX + 2), scene.maxX - w - 2)
            rect.origin.y = max(rect.origin.y, scene.minY + 2)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(.black.opacity(0.65)))
            for (i, text) in resolved.enumerated() {
                ctx.draw(text, at: CGPoint(x: rect.midX, y: rect.minY + 2 + lineH * (CGFloat(i) + 0.5)), anchor: .center)
            }
        }
    }
}

private struct Look {
    let hair: Color
    let skin: Color
    let style: Int

    init(seed: Int) {
        hair = OfficePal.hair[seed % OfficePal.hair.count]
        skin = OfficePal.skin[(seed / 7) % OfficePal.skin.count]
        style = (seed / 31) % 3
    }
}

#Preview {
    let now = Date()
    func agent(_ id: String, _ kind: AgentKind, _ type: String, _ model: String, _ status: AgentStatus, _ mins: Double) -> AgentInfo {
        AgentInfo(id: id, kind: kind, agentType: type, title: "Задача \(id)", model: model, status: status,
                  startedAt: now.addingTimeInterval(-mins * 60), lastActivity: now,
                  currentAction: "Write app.js", tokens: TokenUsage(input: 1200, cacheWrite: 30000, cacheRead: 420_000, output: 8500))
    }
    let session = AgentSession(
        id: "preview", projectName: "Notchius", projectPath: "/tmp/Notchius", title: "Офис агентов",
        model: "claude-opus-5", isActive: true, lastActivity: now, currentAction: "Task",
        tokens: TokenUsage(input: 500, cacheWrite: 10000, cacheRead: 90000, output: 3000),
        agents: [
            agent("a1", .coder, "boss-coder", "claude-sonnet-5-5", .running, 3),
            agent("a2", .coder, "boss-coder", "claude-sonnet-5-5", .running, 5),
            agent("a3", .scout, "boss-scout", "claude-haiku-5-5", .running, 1),
            agent("a4", .coder, "boss-coder", "claude-sonnet-5-5", .finished, 9),
        ])
    return AgentsOffice(session: session, animate: true)
        .frame(width: 620, height: 360)
        .background(Color.black)
}
