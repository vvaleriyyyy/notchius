import SwiftUI

struct MusicView: View {
    @EnvironmentObject var music: MusicService

    var body: some View {
        if let t = music.track {
            HStack(alignment: .top, spacing: 16) {
                artwork
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text([t.artist, t.album].filter { !$0.isEmpty }.joined(separator: " — "))
                                .font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Label(t.player.name, systemImage: "waveform")
                            .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 18) {
                        IconButton(systemName: "backward.fill", size: 14, help: "Предыдущий") { music.previous() }
                        IconButton(systemName: t.isPlaying ? "pause.fill" : "play.fill", size: 20,
                                   help: t.isPlaying ? "Пауза" : "Играть") { music.playPause() }
                        IconButton(systemName: "forward.fill", size: 14, help: "Следующий") { music.next() }
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 8)
                    ProgressBar(position: t.position, duration: t.duration) { music.seek(to: $0) }
                }
            }
        } else if music.needsPermission {
            EmptyHint(icon: "lock", title: "Нужно разрешение",
                      subtitle: "Системные настройки → Конфиденциальность → Автоматизация → Notchius")
        } else {
            EmptyHint(icon: "music.note", title: "Ничего не играет",
                      subtitle: "Включите трек в Apple Music или Spotify")
        }
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.faint)
            if let img = music.artwork {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: 28)).foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 110, height: 110)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ProgressBar: View {
    let position: Double
    let duration: Double
    let onSeek: (Double) -> Void
    @State private var dragValue: Double?

    var body: some View {
        let shown = dragValue ?? position
        let fraction = duration > 0 ? min(max(shown / duration, 0), 1) : 0
        HStack(spacing: 10) {
            Text(Self.format(shown)).monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule().fill(Color.white).frame(width: geo.size.width * fraction)
                }
                .frame(height: 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragValue = min(max(v.location.x / geo.size.width, 0), 1) * duration }
                    .onEnded { _ in
                        if let d = dragValue { onSeek(d) }
                        dragValue = nil
                    })
            }
            .frame(height: 14)
            Text(Self.format(duration)).monospacedDigit()
        }
        .font(.system(size: 10))
        .foregroundStyle(Theme.secondary)
    }

    static func format(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "0:00" }
        let total = Int(s)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
