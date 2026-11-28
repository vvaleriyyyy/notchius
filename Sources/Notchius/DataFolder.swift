import Foundation

/// Папка данных приложения в контейнере песочницы.
/// До переименования приложение называлось Darik — старую папку один раз переносим.
enum DataFolder {
    static let url: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("Notchius", isDirectory: true)
        let legacy = support.appendingPathComponent("Darik", isDirectory: true)
        if !fm.fileExists(atPath: dir.path), fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dir)
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
