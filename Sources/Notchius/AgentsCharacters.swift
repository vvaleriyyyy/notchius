import SwiftUI

// Маленькие анимированные роботы для вкладки «Агенты».
// Всё рисуется векторно в Canvas в условных единицах: высота 100, ширина 125.

enum RobotRole { case boss, scout, coder, other }

enum RobotActivity { case thinking, searching, reading, typing, terminal, delegating, waiting, done, idle }

extension RobotActivity {
    /// По иконке последнего шага (AgentStep.icon) и статусу.
    init(stepIcon: String?, status: AgentStatus) {
        switch status {
        case .finished: self = .done
        case .idle: self = .idle
        case .running:
            switch stepIcon {
            case "magnifyingglass", "globe": self = .searching
            case "doc": self = .reading
            case "doc.text", "pencil": self = .typing
            case "terminal": self = .terminal
            case "person.2", "paperplane": self = .delegating
            case "checkmark.seal": self = .done
            default: self = .thinking
            }
        }
    }
}

extension RobotRole {
    var accent: Color {
        switch self {
        case .boss: return Color(red: 1.0, green: 0.75, blue: 0.28)
        case .scout: return Color(red: 0.353, green: 0.784, blue: 0.980)
        case .coder: return Color(red: 0.388, green: 0.902, blue: 0.745)
        case .other: return Color(red: 0.72, green: 0.70, blue: 0.92)
        }
    }

    fileprivate var blinkPeriod: Double {
        switch self {
        case .boss: return 4.6
        case .scout: return 3.2
        case .coder: return 3.9
        case .other: return 4.2
        }
    }

    fileprivate var blinkShift: Double {
        switch self {
        case .boss: return 0.7
        case .scout: return 1.9
        case .coder: return 0.2
        case .other: return 2.6
        }
    }
}

struct RobotView: View {
    let role: RobotRole
    let activity: RobotActivity
    var size: CGFloat = 40
    var animate: Bool = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animate)) { tl in
            let t = animate ? tl.date.timeIntervalSinceReferenceDate : 0.5
            Canvas { ctx, sz in
                var c = ctx
                let u = sz.height / 100
                c.translateBy(x: (sz.width - 125 * u) / 2, y: 0)
                c.scaleBy(x: u, y: u)
                RobotPainter(role: role, activity: activity, t: t).draw(c)
            }
        }
        .frame(width: size * 1.25, height: size)
    }
}

// MARK: - Рисование

private enum HeldItem { case laptop, console, lens, wrench, paper }

private struct RobotPainter {
    let role: RobotRole
    let activity: RobotActivity
    let t: Double

    private let cx: CGFloat = 62.5
    private var accent: Color { role.accent }
    private var typingLike: Bool { activity == .typing || activity == .terminal }

    private var item: HeldItem {
        if activity == .reading { return .paper }
        if activity == .searching { return .lens }
        switch role {
        case .coder: return .laptop
        case .boss: return .console
        case .scout: return .lens
        case .other: return .wrench
        }
    }

    // Покачивание тела.
    private var bob: CGFloat {
        switch activity {
        case .waiting: return CGFloat(sin(t * 1.8) * 1.3)
        case .idle: return CGFloat(sin(t * 1.0) * 0.6)
        case .done: return 0
        default: return CGFloat(sin(t * 3) * 0.4)
        }
    }

    private var tilt: Double {
        switch activity {
        case .waiting: return sin(t * 1.2) * 1.5
        case .delegating: return sin(t * 2) * 3.5
        default: return 0
        }
    }

    // MARK: Общий порядок

    func draw(_ ctx: GraphicsContext) {
        var r = ctx
        if activity == .done { r.opacity = 0.6 }
        r.translateBy(x: 0, y: bob)
        r.translateBy(x: cx, y: 80)
        r.rotate(by: .degrees(tilt))
        r.translateBy(x: -cx, y: -80)
        drawRobot(&r)
        drawOverlays(ctx)
    }

    private func drawRobot(_ c: inout GraphicsContext) {
        // свечение вокруг головы: два полупрозрачных круга
        if activity != .done && activity != .idle {
            c.fill(Path(ellipseIn: CGRect(x: cx - 32, y: 7, width: 64, height: 64)), with: .color(accent.opacity(0.05)))
            c.fill(Path(ellipseIn: CGRect(x: cx - 25, y: 14, width: 50, height: 50)), with: .color(accent.opacity(0.05)))
        }
        drawAntenna(&c)
        drawHead(&c)
        drawBody(&c)

        let lift = liftPair()
        let lens = lensCenter()
        var left = CGPoint(x: cx - 18, y: 78)
        var right = CGPoint(x: cx + 18, y: 78)

        switch item {
        case .laptop:
            drawLaptop(&c)
            left = CGPoint(x: cx - 11, y: 88 - lift.0)
            right = CGPoint(x: cx + 11, y: 88 - lift.1)
        case .console:
            drawConsole(&c)
            left = CGPoint(x: cx - 9, y: 88 - lift.0)
            right = CGPoint(x: cx + 9, y: 88 - lift.1)
        case .lens:
            drawLens(&c, lens)
            right = CGPoint(x: lens.x + 8.5, y: lens.y + 8.5)
            left = CGPoint(x: cx - 18 + (lens.x - cx) * 0.2, y: 78)
        case .wrench:
            right = CGPoint(x: cx + 20, y: 77)
            left = CGPoint(x: cx - 18, y: 78 - lift.0)
            drawWrench(&c, at: right)
        case .paper:
            drawPaper(&c)
            left = CGPoint(x: cx - 12, y: 83)
            right = CGPoint(x: cx + 12, y: 83)
        }
        drawArm(&c, from: CGPoint(x: cx - 12, y: 63), to: left)
        drawArm(&c, from: CGPoint(x: cx + 12, y: 63), to: right)
    }

    private func liftPair() -> (CGFloat, CGFloat) {
        guard typingLike else { return (0, 0) }
        return (CGFloat(max(0, sin(t * 14))) * 2.2, CGFloat(max(0, sin(t * 14 + .pi))) * 2.2)
    }

    private func lensCenter() -> CGPoint {
        let s = activity == .searching ? sin(t * 2.2) * 11 : sin(t * 1.2) * 1.5
        return CGPoint(x: cx + 2 + CGFloat(s), y: 72)
    }

    // MARK: Части робота

    private var ledColor: Color { activity == .idle ? Color.orange : accent }

    private var ledIntensity: Double {
        switch activity {
        case .done: return 0.35
        case .waiting: return 0.55 + 0.45 * sin(t * 1.8)
        case .idle: return 0.5 + 0.4 * sin(t * 1.2)
        default: return 0.6 + 0.4 * sin(t * 5)
        }
    }

    private func drawAntenna(_ c: inout GraphicsContext) {
        let led = CGPoint(x: cx, y: 16)
        var stem = Path()
        stem.move(to: CGPoint(x: cx, y: 25))
        stem.addLine(to: CGPoint(x: cx, y: 18))
        c.stroke(stem, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        let k = ledIntensity
        c.fill(Path(ellipseIn: CGRect(x: led.x - 7, y: led.y - 7, width: 14, height: 14)), with: .color(ledColor.opacity(0.10 + 0.14 * k)))
        c.fill(Path(ellipseIn: CGRect(x: led.x - 4.8, y: led.y - 4.8, width: 9.6, height: 9.6)), with: .color(ledColor.opacity(0.18 + 0.2 * k)))
        c.fill(Path(ellipseIn: CGRect(x: led.x - 2.7, y: led.y - 2.7, width: 5.4, height: 5.4)), with: .color(ledColor.opacity(0.65 + 0.35 * k)))

        if role == .boss {
            var crown = Path()
            crown.move(to: CGPoint(x: cx - 5.5, y: 11.5))
            crown.addLine(to: CGPoint(x: cx - 5.5, y: 5.5))
            crown.addLine(to: CGPoint(x: cx - 2.7, y: 8.2))
            crown.addLine(to: CGPoint(x: cx, y: 4))
            crown.addLine(to: CGPoint(x: cx + 2.7, y: 8.2))
            crown.addLine(to: CGPoint(x: cx + 5.5, y: 5.5))
            crown.addLine(to: CGPoint(x: cx + 5.5, y: 11.5))
            crown.closeSubpath()
            c.fill(crown, with: .color(accent))
        }
        if role == .scout {
            // радар: дуги вокруг огонька
            let phase = activity == .done || activity == .idle ? 0.3 : 0.5 + 0.5 * sin(t * 4)
            for (i, rad) in [6.5, 10.0].enumerated() {
                var arc = Path()
                arc.addArc(center: led, radius: CGFloat(rad), startAngle: .degrees(-145), endAngle: .degrees(-35), clockwise: false)
                let o = i == 0 ? 0.2 + 0.5 * phase : 0.7 - 0.5 * phase
                c.stroke(arc, with: .color(accent.opacity(max(0.1, o))), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            }
        }
    }

    private func drawHead(_ c: inout GraphicsContext) {
        let head = CGRect(x: cx - 21, y: 25, width: 42, height: 30)
        c.fill(Path(roundedRect: head, cornerRadius: 11), with: .color(Color(white: 0.17)))
        c.stroke(Path(roundedRect: head, cornerRadius: 11), with: .color(accent.opacity(0.9)), lineWidth: 1.3)
        c.fill(Path(roundedRect: head.insetBy(dx: 3.2, dy: 3.2), cornerRadius: 8), with: .color(Color(white: 0.07)))
        drawEyes(&c)
    }

    private func drawEyes(_ c: inout GraphicsContext) {
        let ey: CGFloat = 40
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        switch activity {
        case .searching: dx = CGFloat(sin(t * 2.2) * 2.6)
        case .reading:
            let ph = t * 1.2
            dx = CGFloat(ph - floor(ph)) * 5 - 2.5
            dy = CGFloat(Int(floor(ph)) % 3 - 1) * 1.8 + 1.5
        case .thinking: dx = 1.6; dy = -2
        case .typing, .terminal: dy = 1.6
        default: break
        }

        let period = role.blinkPeriod
        let phase = (t + role.blinkShift).truncatingRemainder(dividingBy: period)
        var b = 1.0
        if phase > period - 0.16 { b = max(0.1, abs(phase - (period - 0.08)) / 0.08) }

        for sx in [-1.0, 1.0] {
            let x = cx + CGFloat(sx) * 8.5 + dx
            switch activity {
            case .done:
                var p = Path()
                p.move(to: CGPoint(x: x - 3.6, y: ey + 2))
                p.addQuadCurve(to: CGPoint(x: x + 3.6, y: ey + 2), control: CGPoint(x: x, y: ey + 2 - 6.5 * CGFloat(b)))
                c.stroke(p, with: .color(accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            case .idle:
                let r = CGRect(x: x - 2.8, y: ey + 1.5, width: 5.6, height: 2.6)
                c.fill(Path(roundedRect: r, cornerRadius: 1.3), with: .color(accent.opacity(0.85)))
            default:
                let h = 9 * CGFloat(b)
                let r = CGRect(x: x - 2.6, y: ey + dy - h / 2, width: 5.2, height: h)
                c.fill(Path(roundedRect: r, cornerRadius: 2.6), with: .color(accent))
            }
        }
    }

    private func drawBody(_ c: inout GraphicsContext) {
        let body = CGRect(x: cx - 13, y: 57, width: 26, height: 29)
        c.fill(Path(roundedRect: body, cornerRadius: 8), with: .color(Color(white: 0.14)))
        c.stroke(Path(roundedRect: body, cornerRadius: 8), with: .color(accent.opacity(0.35)), lineWidth: 1)

        // база: подставка и два колёсика
        c.fill(Path(roundedRect: CGRect(x: cx - 12, y: 86, width: 24, height: 3.5), cornerRadius: 1.75), with: .color(Color(white: 0.2)))
        for sx in [-1.0, 1.0] {
            c.fill(Path(ellipseIn: CGRect(x: cx + CGFloat(sx) * 8 - 2.6, y: 88.5, width: 5.2, height: 5.2)), with: .color(Color(white: 0.4)))
        }
        let chest = activity == .idle ? Color.orange : accent
        c.fill(Path(ellipseIn: CGRect(x: cx - 2.2, y: 61, width: 4.4, height: 4.4)), with: .color(chest.opacity(activity == .done ? 0.5 : 0.85)))
    }

    private func drawArm(_ c: inout GraphicsContext, from: CGPoint, to: CGPoint) {
        let side: CGFloat = from.x < cx ? -1 : 1
        let elbow = CGPoint(x: (from.x + to.x) / 2 + side * 5, y: (from.y + to.y) / 2 + 1)
        var p = Path()
        p.move(to: from)
        p.addLine(to: elbow)
        p.addLine(to: to)
        c.stroke(p, with: .color(Color(white: 0.6)), style: StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round))
        c.fill(Path(ellipseIn: CGRect(x: to.x - 2.5, y: to.y - 2.5, width: 5, height: 5)), with: .color(Color(white: 0.78)))
    }

    // MARK: Предметы

    private func drawLaptop(_ c: inout GraphicsContext) {
        let screen = CGRect(x: cx - 16, y: 72, width: 32, height: 16)
        c.fill(Path(roundedRect: screen, cornerRadius: 3), with: .color(Color(white: 0.07)))
        c.stroke(Path(roundedRect: screen, cornerRadius: 3), with: .color(accent.opacity(0.85)), lineWidth: 1.2)
        drawScreenRows(&c, screen)
        c.fill(Path(roundedRect: CGRect(x: cx - 21, y: 88, width: 42, height: 4), cornerRadius: 2), with: .color(Color(white: 0.32)))
    }

    private func drawConsole(_ c: inout GraphicsContext) {
        for sx in [-1.0, 1.0] {
            let x = sx < 0 ? cx - 31 : cx + 4
            let screen = CGRect(x: x, y: 68, width: 27, height: 17)
            c.fill(Path(roundedRect: screen, cornerRadius: 3), with: .color(Color(white: 0.07)))
            c.stroke(Path(roundedRect: screen, cornerRadius: 3), with: .color(accent.opacity(0.85)), lineWidth: 1.2)
            drawScreenRows(&c, screen)
            c.fill(Path(CGRect(x: x + 11.5, y: 85, width: 4, height: 3)), with: .color(Color(white: 0.3)))
        }
        c.fill(Path(roundedRect: CGRect(x: cx - 35, y: 88, width: 70, height: 5), cornerRadius: 2.5), with: .color(Color(white: 0.32)))
    }

    private func drawScreenRows(_ c: inout GraphicsContext, _ screen: CGRect) {
        let inner = screen.insetBy(dx: 3, dy: 3)
        let rowH: CGFloat = 4
        let scrolling = typingLike
        let prompt = activity == .terminal
        let speed = 7.0
        let sc = scrolling ? CGFloat((t * speed).truncatingRemainder(dividingBy: Double(rowH))) : 0
        let base = scrolling ? Int(floor(t * speed / Double(rowH))) : 0
        let n = Int(inner.height / rowH) + 1
        for k in 0...n {
            let y = inner.minY + CGFloat(k) * rowH - sc
            if y < inner.minY - 0.05 || y > inner.maxY - 1.6 { continue }
            let id = base + k
            let off: CGFloat = prompt ? 4 : 0
            let w = min(inner.width - off, 5 + CGFloat((id * 37 + 11) % 13) * 1.4)
            let o = scrolling ? 0.85 : 0.35
            if prompt {
                var ch = Path()
                ch.move(to: CGPoint(x: inner.minX, y: y - 0.2))
                ch.addLine(to: CGPoint(x: inner.minX + 1.6, y: y + 0.8))
                ch.addLine(to: CGPoint(x: inner.minX, y: y + 1.8))
                c.stroke(ch, with: .color(accent.opacity(o)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
            }
            c.fill(Path(roundedRect: CGRect(x: inner.minX + off, y: y, width: max(2, w), height: 1.6), cornerRadius: 0.8), with: .color(accent.opacity(o)))
        }
    }

    private func drawLens(_ c: inout GraphicsContext, _ p: CGPoint) {
        var handle = Path()
        handle.move(to: CGPoint(x: p.x + 5.6, y: p.y + 5.6))
        handle.addLine(to: CGPoint(x: p.x + 11, y: p.y + 11))
        c.stroke(handle, with: .color(accent), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        let rect = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)
        c.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.18)))
        c.stroke(Path(ellipseIn: rect), with: .color(Color(white: 0.9)), lineWidth: 2.2)
        var hl = Path()
        hl.addArc(center: p, radius: 4.8, startAngle: .degrees(200), endAngle: .degrees(255), clockwise: false)
        c.stroke(hl, with: .color(Color.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }

    private func drawWrench(_ c: inout GraphicsContext, at hand: CGPoint) {
        var w = c
        let rock = typingLike ? sin(t * 5) * 8 : sin(t * 1.2) * 3
        w.translateBy(x: hand.x, y: hand.y)
        w.rotate(by: .degrees(25 + rock))
        w.fill(Path(roundedRect: CGRect(x: -1.9, y: -13, width: 3.8, height: 15), cornerRadius: 1.9), with: .color(Color(white: 0.85)))
        var head = Path()
        head.addArc(center: CGPoint(x: 0, y: -17), radius: 5, startAngle: .degrees(-60), endAngle: .degrees(240), clockwise: false)
        w.stroke(head, with: .color(accent), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
    }

    private func drawPaper(_ c: inout GraphicsContext) {
        var p = c
        p.translateBy(x: cx, y: 76)
        p.rotate(by: .degrees(-3))
        let rect = CGRect(x: -12, y: -12, width: 24, height: 24)
        p.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(Color(white: 0.93)))
        p.fill(Path(roundedRect: CGRect(x: -8.5, y: -8.5, width: 10, height: 2), cornerRadius: 1), with: .color(accent))
        for i in 0..<4 {
            let w: CGFloat = i == 3 ? 9 : 17
            p.fill(Path(roundedRect: CGRect(x: -8.5, y: -3.5 + CGFloat(i) * 4.2, width: w, height: 1.5), cornerRadius: 0.75), with: .color(Color(white: 0.55)))
        }
    }

    // MARK: Надстройки (не вращаются вместе с телом)

    private func drawOverlays(_ c: GraphicsContext) {
        var c = c
        switch activity {
        case .thinking:
            drawBubble(&c)
            for i in 0..<3 {
                let k = 0.5 + 0.5 * max(0, sin(t * 4 - Double(i) * 0.9))
                let r = 1.1 + 1.2 * CGFloat(k)
                let x = cx + 28.5 + CGFloat(i) * 6.5
                c.fill(Path(ellipseIn: CGRect(x: x - r, y: 8.5 - r, width: r * 2, height: r * 2)), with: .color(accent.opacity(0.35 + 0.65 * k)))
            }
        case .terminal:
            drawBubble(&c)
            var ch = Path()
            ch.move(to: CGPoint(x: cx + 27, y: 4.8))
            ch.addLine(to: CGPoint(x: cx + 31.5, y: 8.5))
            ch.addLine(to: CGPoint(x: cx + 27, y: 12.2))
            c.stroke(ch, with: .color(accent), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            if sin(t * 6) > -0.2 {
                c.fill(Path(roundedRect: CGRect(x: cx + 33.5, y: 11.2, width: 7, height: 1.7), cornerRadius: 0.85), with: .color(accent))
            }
        case .delegating:
            let p = (t * 0.55).truncatingRemainder(dividingBy: 1)
            let x = cx + 26 + CGFloat(p) * 38
            let y = 44 - CGFloat(p) * 26 + CGFloat(sin(p * 6)) * 1.5
            var pl = c
            pl.opacity = min(1, (1 - p) * 4)
            pl.translateBy(x: x, y: y)
            pl.rotate(by: .degrees(-18))
            var a = Path()
            a.move(to: CGPoint(x: 7, y: 0))
            a.addLine(to: CGPoint(x: -5, y: -4))
            a.addLine(to: CGPoint(x: -2, y: 0))
            a.closeSubpath()
            var b = Path()
            b.move(to: CGPoint(x: 7, y: 0))
            b.addLine(to: CGPoint(x: -5, y: 3.5))
            b.addLine(to: CGPoint(x: -2, y: 0))
            b.closeSubpath()
            pl.fill(a, with: .color(Color.white.opacity(0.95)))
            pl.fill(b, with: .color(accent))
        case .idle:
            for i in 0..<2 {
                let p = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                let s = 3 + 3.5 * CGFloat(p)
                let x = cx + 24 + CGFloat(p) * 9
                let y = 26 - CGFloat(p) * 20
                var z = Path()
                z.move(to: CGPoint(x: x, y: y))
                z.addLine(to: CGPoint(x: x + s, y: y))
                z.addLine(to: CGPoint(x: x, y: y + s))
                z.addLine(to: CGPoint(x: x + s, y: y + s))
                c.stroke(z, with: .color(Color.white.opacity(0.85 * sin(p * .pi))), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
        case .done:
            let center = CGPoint(x: cx + 37, y: 63)
            let rect = CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)
            c.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.22)))
            c.stroke(Path(ellipseIn: rect), with: .color(accent), lineWidth: 1.6)
            var ck = Path()
            ck.move(to: CGPoint(x: center.x - 3.6, y: center.y + 0.3))
            ck.addLine(to: CGPoint(x: center.x - 1, y: center.y + 3))
            ck.addLine(to: CGPoint(x: center.x + 4, y: center.y - 3))
            c.stroke(ck, with: .color(accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        default:
            break
        }
    }

    private func drawBubble(_ c: inout GraphicsContext) {
        let rect = CGRect(x: cx + 21, y: 1, width: 31, height: 15)
        c.fill(Path(roundedRect: rect, cornerRadius: 7.5), with: .color(Color(white: 0.17)))
        c.stroke(Path(roundedRect: rect, cornerRadius: 7.5), with: .color(accent.opacity(0.6)), lineWidth: 1)
        c.fill(Path(ellipseIn: CGRect(x: cx + 19, y: 18.5, width: 3.6, height: 3.6)), with: .color(Color(white: 0.17)))
        c.fill(Path(ellipseIn: CGRect(x: cx + 17, y: 22.5, width: 2.2, height: 2.2)), with: .color(Color(white: 0.17)))
    }
}

// MARK: - Превью

#Preview {
    let activities: [RobotActivity] = [.thinking, .searching, .reading, .typing, .terminal, .delegating, .waiting, .done, .idle]
    let roles: [RobotRole] = [.boss, .scout, .coder, .other]
    return VStack(alignment: .leading, spacing: 8) {
        ForEach(0..<roles.count, id: \.self) { r in
            HStack(spacing: 6) {
                ForEach(0..<activities.count, id: \.self) { a in
                    RobotView(role: roles[r], activity: activities[a], size: 56)
                }
            }
        }
    }
    .padding(16)
    .background(Color.black)
}
