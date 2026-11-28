// Рисует иконку Notchius (1024×1024 PNG). Запуск: swift tools/make-icon.swift out.png
import AppKit

let S: CGFloat = 1024
let out = CommandLine.arguments[1]
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Координаты сверху вниз, как в дизайне.
ctx.translateBy(x: 0, y: S)
ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locs)!
}

// 1. Подложка-сквиркл по сетке macOS (824×824, отступ 100).
let base = CGRect(x: 100, y: 100, width: 824, height: 824)
let basePath = CGPath(roundedRect: base, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 36, color: color(0x000000, 0.35))
ctx.addPath(basePath); ctx.setFillColor(color(0x0E0F16)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(basePath); ctx.clip()
ctx.drawLinearGradient(gradient([color(0x2A2D44), color(0x12131C), color(0x08080C)], [0, 0.55, 1]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

// 2. «Экран» с закатным градиентом, как обои на видео.
let screen = CGRect(x: 176, y: 236, width: 672, height: 560)
let screenPath = CGPath(roundedRect: screen, cornerWidth: 64, cornerHeight: 64, transform: nil)
ctx.saveGState()
ctx.addPath(screenPath); ctx.clip()
ctx.drawLinearGradient(gradient([color(0x3B3A63), color(0x8C6A8E), color(0xE7A07A), color(0x2A2238)],
                                [0, 0.45, 0.72, 1]),
                       start: CGPoint(x: 512, y: screen.minY), end: CGPoint(x: 512, y: screen.maxY), options: [])
// мягкое свечение у чёлки
ctx.drawRadialGradient(gradient([color(0xFFD7B0, 0.55), color(0xFFD7B0, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 470), endRadius: 330, options: [])
ctx.restoreGState()
ctx.addPath(screenPath); ctx.setStrokeColor(color(0xFFFFFF, 0.14)); ctx.setLineWidth(4); ctx.strokePath()

// 3. Панель, выросшая из чёлки (с «ушками» сверху).
let pw: CGFloat = 470, ph: CGFloat = 232, r: CGFloat = 64, ear: CGFloat = 26
let px = 512 - pw / 2, py = screen.minY
let panel = CGMutablePath()
panel.move(to: CGPoint(x: px - ear, y: py))
panel.addQuadCurve(to: CGPoint(x: px, y: py + ear), control: CGPoint(x: px, y: py))
panel.addLine(to: CGPoint(x: px, y: py + ph - r))
panel.addQuadCurve(to: CGPoint(x: px + r, y: py + ph), control: CGPoint(x: px, y: py + ph))
panel.addLine(to: CGPoint(x: px + pw - r, y: py + ph))
panel.addQuadCurve(to: CGPoint(x: px + pw, y: py + ph - r), control: CGPoint(x: px + pw, y: py + ph))
panel.addLine(to: CGPoint(x: px + pw, y: py + ear))
panel.addQuadCurve(to: CGPoint(x: px + pw + ear, y: py), control: CGPoint(x: px + pw, y: py))
panel.closeSubpath()
ctx.saveGState()
ctx.addPath(screenPath); ctx.clip()
ctx.setShadow(offset: CGSize(width: 0, height: 22), blur: 40, color: color(0x000000, 0.55))
ctx.addPath(panel); ctx.setFillColor(color(0x050507)); ctx.fillPath()
ctx.restoreGState()

// 4. Мини-плеер внутри панели: обложка, две строки, кнопка.
let art = CGRect(x: px + 44, y: py + 58, width: 124, height: 124)
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: art, cornerWidth: 30, cornerHeight: 30, transform: nil)); ctx.clip()
ctx.drawLinearGradient(gradient([color(0xFF8A5B), color(0xE5487A), color(0x7B5CFF)], [0, 0.55, 1]),
                       start: CGPoint(x: art.minX, y: art.minY), end: CGPoint(x: art.maxX, y: art.maxY), options: [])
ctx.restoreGState()

func line(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ a: CGFloat) {
    ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: 22), cornerWidth: 11, cornerHeight: 11, transform: nil))
    ctx.setFillColor(color(0xFFFFFF, a)); ctx.fillPath()
}
line(art.maxX + 34, art.minY + 22, 180, 0.95)
line(art.maxX + 34, art.minY + 64, 120, 0.42)
// прогресс
line(art.maxX + 34, art.maxY - 22, 210, 0.16)
line(art.maxX + 34, art.maxY - 22, 96, 0.85)

ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
