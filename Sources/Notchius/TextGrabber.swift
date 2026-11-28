import AppKit
import ScreenCaptureKit
import Vision

/// «Текст с экрана»: выделяешь область — Vision распознаёт текст прямо на Mac и кладёт его в буфер.
/// Снимок области делается только по команде пользователя и никуда не сохраняется.
final class TextGrabber {
    /// Результат: распознанный текст, nil — ничего не найдено, или текст ошибки.
    var onResult: (Result<String?, GrabError>) -> Void = { _ in }

    enum GrabError: Error {
        case noPermission, unsupported, failed

        var message: String {
            switch self {
            case .noPermission: "Нужен доступ к записи экрана"
            case .unsupported: "Нужна macOS 15.2 или новее"
            case .failed: "Не удалось распознать"
            }
        }
    }

    private var overlay: SelectionWindow?

    func start() {
        guard overlay == nil else { return }
        guard CGPreflightScreenCaptureAccess() else {
            // Система покажет запрос; после включения галочки Notchius нужно перезапустить.
            CGRequestScreenCaptureAccess()
            onResult(.failure(.noPermission))
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let window = SelectionWindow(screen: screen) { [weak self] rect in
            guard let self else { return }
            self.overlay?.orderOut(nil)
            self.overlay = nil
            guard let rect else { return }
            // Даём оверлею исчезнуть, чтобы он не попал в снимок.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.capture(rect) }
        }
        overlay = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func capture(_ rect: NSRect) {
        // Координаты AppKit (начало снизу) → глобальные координаты дисплеев (начало сверху).
        let primaryHeight = NSScreen.screens[0].frame.maxY
        let cgRect = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
        guard #available(macOS 15.2, *) else {
            onResult(.failure(.unsupported))
            return
        }
        SCScreenshotManager.captureImage(in: cgRect) { [weak self] image, _ in
            guard let self else { return }
            guard let image else {
                DispatchQueue.main.async { self.onResult(.failure(.failed)) }
                return
            }
            let text = Self.recognize(image)
            DispatchQueue.main.async { self.onResult(.success(text)) }
        }
    }

    private static func recognize(_ image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ru-RU", "en-US"]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// Полупрозрачный слой на весь экран для выделения области мышью. Esc — отмена.
private final class SelectionWindow: NSWindow {
    init(screen: NSScreen, completion: @escaping (NSRect?) -> Void) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .screenSaver
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.completion = { [weak self] local in
            guard let self, let local else { completion(nil); return }
            completion(self.convertToScreen(local))
        }
        contentView = view
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    var completion: (NSRect?) -> Void = { _ in }
    private var start: NSPoint?
    private var current: NSPoint?

    private var selection: NSRect? {
        guard let start, let current else { return nil }
        return NSRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(start.x - current.x), height: abs(start.y - current.y))
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds)
        if let sel = selection {
            path.append(NSBezierPath(rect: sel))
            path.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.3).setFill()
        path.fill()
        if let sel = selection {
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: sel.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            border.stroke()
        } else {
            let hint = "Выделите область с текстом · Esc — отмена" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium),
                                                        .foregroundColor: NSColor.white]
            let size = hint.size(withAttributes: attrs)
            hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        if let sel = selection, sel.width > 4, sel.height > 4 { completion(sel) } else { completion(nil) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { completion(nil) } else { super.keyDown(with: event) }
    }
}
