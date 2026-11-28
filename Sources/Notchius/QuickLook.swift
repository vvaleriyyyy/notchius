import AppKit
import Quartz

/// Системный Quick Look для файлов с полки — то же окно, что по пробелу в Finder
/// (с Live Text: текст на картинке можно выделить и скопировать).
final class ShelfPreview: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = ShelfPreview()

    private var urls: [URL] = []

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func toggle(_ urls: [URL]) {
        if isVisible {
            close()
            return
        }
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        self.urls = urls
        // Live Text и стрелки работают, только когда окно просмотра в фокусе.
        NSApp.activate()
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
        // Панель чёлки висит выше меню — поднимаем просмотр над ней.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
    }

    func close() {
        guard isVisible else { return }
        QLPreviewPanel.shared().orderOut(nil)
    }

    // Quick Look ищет, кто им управляет, по цепочке ответчиков. Клик внутри просмотра
    // забирает фокус у чёлки, поэтому управление держит делегат приложения (см. AppDelegate) —
    // иначе просмотр теряет хозяина и закрывается.
    func begin(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func end(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }
}
