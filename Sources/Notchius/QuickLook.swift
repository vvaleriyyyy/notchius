import AppKit
import Quartz

/// Системный Quick Look для файлов с полки — то же окно, что по пробелу в Finder
/// (с Live Text: текст на картинке можно выделить и скопировать).
final class ShelfPreview: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = ShelfPreview()

    private var urls: [URL] = []
    /// Просмотр закрылся любым способом (пробел, Esc, крестик).
    var onClose: () -> Void = {}
    /// Показ, который мы открыли и ещё не обработали его закрытие.
    private var isShown = false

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
        isShown = true
        // Live Text, ⌘C и стрелки работают, только когда окно просмотра в фокусе.
        // Вежливый activate() система может проигнорировать — тогда клавиши уходят в чужое приложение.
        NSApp.activate(ignoringOtherApps: true)
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        // Клик по картинке уводит фокус в системный процесс — окно не должно от этого прятаться.
        panel.hidesOnDeactivate = false
        panel.makeKeyAndOrderFront(nil)
        // Панель чёлки висит выше меню — поднимаем просмотр над ней.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
    }

    /// Курсор над окном просмотра. Картинку в нём рисует отдельный системный процесс,
    /// поэтому клики по ней приходят к нам как клики «в другом приложении».
    var containsMouse: Bool {
        isVisible && QLPreviewPanel.shared().frame.contains(NSEvent.mouseLocation)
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
        finishIfHidden()
        // Окно гаснет с анимацией и всё это время считается видимым — проверяем ещё раз позже.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.finishIfHidden() }
    }

    /// Закрытие обрабатываем ровно один раз: возврат фокуса снова дёргает begin/end,
    /// и без флага вышел бы бесконечный круг.
    private func finishIfHidden() {
        guard isShown, !isVisible else { return }
        isShown = false
        onClose()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls[index] as NSURL
    }
}
