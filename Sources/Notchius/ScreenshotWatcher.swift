import AppKit

/// Следит за папкой, которую выбрал пользователь, и сообщает о новых снимках экрана.
/// Доступ к папке — через security-scoped bookmark, других папок приложение не видит.
final class ScreenshotWatcher: ObservableObject {
    @Published private(set) var folder: URL?
    var onNew: ((URL) -> Void)?

    private let bookmarkKey = "screenshotFolderBookmarkRW"
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []

    init() { restore() }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Выбрать"
        panel.message = "Папка, куда macOS сохраняет снимки экрана (⌘⇧5 → Параметры → Сохранить в)"
        panel.directoryURL = folder ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? url.bookmarkData(options: .withSecurityScope,
                                               includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        start(url)
    }

    func disable() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        stop()
    }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else {
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
            return
        }
        start(url)
        if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope,
                                                    includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
    }

    private func start(_ url: URL) {
        stop()
        guard url.startAccessingSecurityScopedResource() else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            url.stopAccessingSecurityScopedResource()
            return
        }
        folder = url
        known = Set(contents(of: url).map(\.lastPathComponent))
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        src.setEventHandler { [weak self] in self?.scan() }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func stop() {
        source?.cancel()
        source = nil
        folder?.stopAccessingSecurityScopedResource()
        folder = nil
        known = []
    }

    private func contents(of url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                       options: [.skipsHiddenFiles])) ?? []
    }

    private func scan() {
        guard let folder else { return }
        let files = contents(of: folder)
        let fresh = files.filter { !known.contains($0.lastPathComponent) }
        known = Set(files.map(\.lastPathComponent))
        for url in fresh {
            if Self.isScreenCapture(url) {
                onNew?(url)
            } else {
                // Метка иногда появляется чуть позже самого файла.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                    if Self.isScreenCapture(url) { self?.onNew?(url) }
                }
            }
        }
    }

    /// Снимки macOS помечает атрибутом kMDItemIsScreenCapture. У записей экрана метки нет,
    /// поэтому их узнаём по типу (видео) и стандартному имени.
    static func isScreenCapture(_ url: URL) -> Bool {
        if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) >= 0 { return true }
        let name = url.lastPathComponent.lowercased()
        let isVideo = ["mov", "mp4"].contains(url.pathExtension.lowercased())
        return isVideo && (name.hasPrefix("запись экрана") || name.hasPrefix("screen recording"))
    }
}
