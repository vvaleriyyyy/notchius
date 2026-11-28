import AppKit
import UniformTypeIdentifiers

/// Действия над файлами: AirDrop, ZIP, Корзина.
enum FileActions {
    static func loadURLs(_ providers: [NSItemProvider], _ done: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock(); urls.append(url); lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { done(urls) }
    }

    @discardableResult
    static func airDrop(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls) else { return false }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
        return true
    }

    /// ZIP без сторонних утилит: копируем файлы во временную папку и просим систему упаковать её
    /// (NSFileCoordinator с .forUploading). Архив остаётся во временной папке приложения.
    static func zip(_ urls: [URL], _ done: @escaping (URL?) -> Void) {
        guard !urls.isEmpty else { done(nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let base = fm.temporaryDirectory.appendingPathComponent("NotchiusZip", isDirectory: true)
            let work = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let name = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Архив"
            let folder = work.appendingPathComponent(name, isDirectory: true)
            var result: URL?
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                for url in urls {
                    try fm.copyItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
                }
                let out = uniqueURL(name, ext: "zip", in: base)
                var error: NSError?
                NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &error) { zipURL in
                    if (try? fm.copyItem(at: zipURL, to: out)) != nil { result = out }
                }
            } catch {}
            try? fm.removeItem(at: work)
            DispatchQueue.main.async { done(result) }
        }
    }

    /// Перемещает файлы в Корзину. Возвращает, сколько получилось.
    static func trash(_ urls: [URL]) -> Int {
        urls.reduce(0) { n, url in
            (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil ? n + 1 : n
        }
    }

    private static func uniqueURL(_ name: String, ext: String, in dir: URL) -> URL {
        var url = dir.appendingPathComponent("\(name).\(ext)")
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(name) \(i).\(ext)")
            i += 1
        }
        return url
    }
}
