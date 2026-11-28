import AppKit

enum Player: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var name: String { self == .music ? "Apple Music" : "Spotify" }
}

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var isPlaying: Bool
    var player: Player

    var key: String { "\(player.rawValue)|\(title)|\(artist)|\(album)" }
}

/// Текущий трек через официальный AppleScript-интерфейс Apple Music и Spotify.
/// Скрипты запускаются, только если плеер уже открыт, — Notchius сам ничего не запускает.
final class MusicService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var needsPermission = false

    private enum ScriptResult {
        case ok(NSAppleEventDescriptor)
        case fail(Int)
    }

    private let queue = DispatchQueue(label: "app.notchius.music")
    private var scripts: [String: NSAppleScript] = [:] // доступ только из queue
    private var timer: Timer?
    private var artworkKey: String?
    private var polling = false

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        poll()
    }

    func poll() {
        guard !polling else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let players = Player.allCases.filter { running.contains($0.rawValue) }
        guard !players.isEmpty else {
            track = nil
            artwork = nil
            artworkKey = nil
            needsPermission = false
            return
        }
        polling = true
        queue.async {
            var found: [Track] = []
            var denied = false
            for p in players {
                switch self.run(Self.infoScript(p)) {
                case .ok(let d):
                    if let t = Self.parse(d, p) { found.append(t) }
                case .fail(let code):
                    if code == -1743 { denied = true } // нет разрешения на Автоматизацию
                }
            }
            let best = found.first(where: \.isPlaying) ?? found.first
            DispatchQueue.main.async {
                self.polling = false
                self.needsPermission = denied && best == nil
                if self.track != best { self.track = best }
                guard let best else {
                    self.artwork = nil
                    self.artworkKey = nil
                    return
                }
                if best.key != self.artworkKey {
                    self.artworkKey = best.key
                    self.artwork = nil
                    self.loadArtwork(best)
                }
            }
        }
    }

    func playPause() {
        track?.isPlaying.toggle()
        command("playpause")
    }

    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to seconds: Double) {
        track?.position = seconds
        command("set player position to \(seconds)")
    }

    private func command(_ c: String) {
        guard let p = track?.player else { return }
        let src = "tell application id \"\(p.rawValue)\" to \(c)"
        queue.async {
            _ = self.run(src)
            DispatchQueue.main.async { self.poll() }
        }
    }

    private static func infoScript(_ p: Player) -> String {
        let duration = p == .spotify ? "(duration of t) / 1000" : "duration of t"
        return """
        tell application id "\(p.rawValue)"
            if player state is stopped then return {}
            set t to current track
            return {name of t, artist of t, album of t, \(duration), player position, (player state is playing)}
        end tell
        """
    }

    private static func parse(_ d: NSAppleEventDescriptor, _ p: Player) -> Track? {
        guard d.numberOfItems >= 6 else { return nil }
        func s(_ i: Int) -> String { d.atIndex(i)?.stringValue ?? "" }
        func n(_ i: Int) -> Double { d.atIndex(i)?.doubleValue ?? 0 }
        return Track(title: s(1), artist: s(2), album: s(3), duration: n(4), position: n(5),
                     isPlaying: d.atIndex(6)?.booleanValue ?? false, player: p)
    }

    /// Обложку отдаёт только Apple Music (локально). У Spotify она по ссылке из интернета,
    /// а сеть приложению закрыта, поэтому для Spotify показываем заглушку.
    private func loadArtwork(_ t: Track) {
        guard t.player == .music else { return }
        let src = """
        tell application id "com.apple.Music"
            try
                return data of artwork 1 of current track
            end try
        end tell
        """
        queue.async {
            guard case .ok(let d) = self.run(src) else { return }
            let img = NSImage(data: d.data)
            DispatchQueue.main.async {
                if self.artworkKey == t.key { self.artwork = img }
            }
        }
    }

    private func run(_ source: String) -> ScriptResult {
        let script: NSAppleScript
        if let cached = scripts[source] {
            script = cached
        } else {
            guard let s = NSAppleScript(source: source) else { return .fail(0) }
            scripts[source] = s
            script = s
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error { return .fail(error[NSAppleScript.errorNumber] as? Int ?? 0) }
        return .ok(result)
    }
}
