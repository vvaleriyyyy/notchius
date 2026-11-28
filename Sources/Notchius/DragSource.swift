import AppKit
import SwiftUI

/// Прозрачный слой поверх карточки полки: клик, наведение и перетаскивание
/// сразу нескольких файлов (SwiftUI `onDrag` умеет только один).
struct DragSource: NSViewRepresentable {
    let urls: () -> [URL]
    let image: (URL) -> NSImage
    let onClick: () -> Void
    let onHover: (Bool) -> Void
    var onDragChange: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> DragSourceView { DragSourceView() }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.urls = urls
        view.image = image
        view.onClick = onClick
        view.onHover = onHover
        view.onDragChange = onDragChange
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var urls: () -> [URL] = { [] }
    var image: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    var onClick: () -> Void = {}
    var onHover: (Bool) -> Void = { _ in }
    var onDragChange: (Bool) -> Void = { _ in }

    private var mouseDown: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) { mouseDown = event }

    override func mouseUp(with event: NSEvent) {
        if mouseDown != nil { onClick() }
        mouseDown = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDown else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 4 else { return }
        mouseDown = nil

        let list = urls()
        guard !list.isEmpty else { return }
        let p = convert(event.locationInWindow, from: nil)
        let side: CGFloat = 56
        let items = list.enumerated().map { i, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(min(i, 4)) * 6
            item.setDraggingFrame(NSRect(x: p.x - side / 2 + offset, y: p.y - side / 2 - offset,
                                         width: side, height: side),
                                  contents: image(url))
            return item
        }
        onDragChange(true)
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    /// Наружу — только копирование: оригиналы остаются на месте.
    /// Внутрь самого Notchius не бросаем, чтобы не плодить дубликаты.
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDragChange(false)
    }
}
