import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}

/// Полка хранит только ссылки на файлы в памяти. Файлы не копируются;
/// удаление — только по явной команде и только в Корзину, чтобы можно было вернуть.
final class ShelfStore: ObservableObject {
    static let limit = 50

    @Published private(set) var items: [ShelfItem] = []
    @Published var selected: Set<UUID> = []
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]

    func add(_ providers: [NSItemProvider]) {
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { self.add(url) }
            }
        }
    }

    func add(_ url: URL) {
        guard !items.contains(where: { $0.url == url }) else { return }
        if items.count >= Self.limit, let oldest = items.popLast() {
            thumbnails[oldest.id] = nil
            selected.remove(oldest.id)
        }
        // Новые файлы — слева.
        let item = ShelfItem(url: url)
        items.insert(item, at: 0)
        thumbnails[item.id] = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64),
                                                   scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            guard let image = rep?.nsImage else { return }
            DispatchQueue.main.async {
                if self.items.contains(item) { self.thumbnails[item.id] = image }
            }
        }
    }

    /// Что тащить: все выделенные, если карточка в выделении, иначе только её.
    func dragURLs(for item: ShelfItem) -> [URL] {
        guard selected.contains(item.id), selected.count > 1 else { return [item.url] }
        return items.filter { selected.contains($0.id) }.map(\.url)
    }

    var allSelected: Bool { !items.isEmpty && selected.count == items.count }

    func selectAll() { selected = Set(items.map(\.id)) }

    func toggle(_ item: ShelfItem) {
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    /// Убирает все файлы с полки (сами файлы остаются на месте).
    func clear() {
        items.removeAll()
        thumbnails.removeAll()
        selected.removeAll()
    }

    /// Перемещает файлы в Корзину и убирает их с полки. Возвращает, сколько удалось удалить.
    @discardableResult
    func trash(_ ids: Set<UUID>) -> Int {
        var done = 0
        for item in items where ids.contains(item.id) {
            let gone = !FileManager.default.fileExists(atPath: item.url.path)
            if gone || (try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)) != nil {
                items.removeAll { $0.id == item.id }
                thumbnails[item.id] = nil
                selected.remove(item.id)
                done += 1
            }
        }
        return done
    }

    /// Выбранные файлы, а если ничего не выбрано — все.
    var chosenURLs: [URL] {
        (selected.isEmpty ? items : items.filter { selected.contains($0.id) }).map(\.url)
    }

    func revealSelectedOrAll() {
        NSWorkspace.shared.activateFileViewerSelecting(chosenURLs)
    }
}
