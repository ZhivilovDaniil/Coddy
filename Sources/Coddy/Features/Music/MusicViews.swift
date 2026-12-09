import SwiftUI

/// Страница «Музыка»: Яндекс Музыка — обложка, трек, прогресс, ⏮ ⏯ ⏭.
/// Не запущена — «Моя волна» и ▶ (запустит и включит).
struct MusicPage: View {
    let music: NowPlayingClient

    var body: some View {
        WorkspaceCard {
            HStack(spacing: 16) {
                // Клик по обложке — окно Яндекс Музыки (запущенная из Coddy, она работает в фоне).
                Button { music.showPlayer() } label: {
                    MusicArtwork(image: music.artwork, size: 112)
                }
                .buttonStyle(.plain)
                .help("Открыть Яндекс Музыку")
                VStack(alignment: .leading, spacing: 0) {
                    titles
                    Spacer(minLength: 6)
                    if case .track(let track, let playing) = music.state, track.duration != nil {
                        MusicProgress(music: music, track: track, playing: playing)
                        Spacer(minLength: 6)
                    }
                    controls
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { music.refresh() }
    }

    @ViewBuilder
    private var titles: some View {
        let (title, subtitle) = texts
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.coddyOrange)
                Text("Яндекс Музыка")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.bottom, 3)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
    }

    private var texts: (String, String) {
        switch music.state {
        case .track(let track, _): (track.title, track.artist)
        case .notRunning: ("Моя волна", "Нажми ▶ — запущу Яндекс Музыку")
        case .launching: ("Запускаю…", "Сейчас включится «Моя волна»")
        case .launchFailed: ("Не получилось запустить", "Нажми ▶, чтобы попробовать ещё")
        case .idle: ("Ничего не играет", "Нажми ▶")
        case .unavailable: ("Недоступно", "Эта версия macOS не даёт читать «Сейчас играет»")
        }
    }

    private var controls: some View {
        let playing: Bool = { if case .track(_, let p) = music.state { return p } else { return false } }()
        let hasTrack: Bool = { if case .track = music.state { return true } else { return false } }()
        let canPlay = music.state != .launching && music.state != .unavailable
        return HStack(spacing: 22) {
            MusicButton(symbol: "backward.fill", size: 15, enabled: hasTrack) { music.previous() }
            MusicButton(symbol: playing ? "pause.fill" : "play.fill", size: 22, enabled: canPlay) {
                music.togglePlayPause()
            }
            MusicButton(symbol: "forward.fill", size: 15, enabled: hasTrack) { music.next() }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Обложка; нет обложки — значок Яндекс Музыки.
struct MusicArtwork: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let icon = Self.appIcon {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).padding(size * 0.14)
                    .background(Color.white.opacity(0.06))
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.35)).foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white.opacity(0.06))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }

    static let appIcon: NSImage? = NSWorkspace.shared
        .urlForApplication(withBundleIdentifier: NowPlayingClient.yandexBundleID)
        .map { NSWorkspace.shared.icon(forFile: $0.path) }
}

/// Полоска прогресса: тикает раз в секунду, только пока играет и страница видна; на паузе — без таймера.
/// Клик — перемотка сюда; тянешь — полоска и время едут за курсором, перемотка — когда отпустишь.
struct MusicProgress: View {
    let music: NowPlayingClient
    let track: MusicTrack
    let playing: Bool

    var body: some View {
        if playing, music.scrubFraction == nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                bar(position: track.position(at: context.date) ?? 0)
            }
        } else {
            bar(position: track.position(at: playing ? .now : track.snapshot) ?? 0)
        }
    }

    private func bar(position: Double) -> some View {
        let duration = max(track.duration ?? 1, 1)
        let fraction = music.scrubFraction ?? min(1, position / duration)
        let shown = music.scrubFraction.map { $0 * duration } ?? position
        let active = music.progressHovered || music.scrubFraction != nil
        // Полоска 4 pt в зоне 12 pt (по ней легче попасть мышью); раскладка — как у прежней полоски.
        return VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(active ? 0.22 : 0.15))
                    Capsule().fill(Color.white.opacity(active ? 1 : 0.85))
                        .frame(width: geo.size.width * fraction)
                }
                .frame(height: active ? 7 : 4)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 12)
            .overlay {
                ProgressMouse(
                    onScrub: { music.scrub($0) },
                    onCommit: { music.scrub(nil); music.seek(to: $0 * duration) })
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { music.progressFrame = $0 }
            .onDisappear { music.progressFrame = nil; music.scrub(nil); music.pointerMoved(to: nil) }
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: active)
            HStack {
                Text(Self.format(shown))
                Spacer()
                Text("-" + Self.format(max(0, duration - shown)))
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.45))
        }
        .padding(.top, -4)
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Мышь на полоске (AppKit: жесты SwiftUI в неактивной панели не работают).
/// Доли трека: 0 — начало, 1 — конец.
private struct ProgressMouse: NSViewRepresentable {
    var onScrub: (Double) -> Void
    var onCommit: (Double) -> Void

    func makeNSView(context: Context) -> ProgressMouseView { ProgressMouseView() }

    func updateNSView(_ view: ProgressMouseView, context: Context) {
        view.onScrub = onScrub
        view.onCommit = onCommit
    }
}

private final class ProgressMouseView: NSView {
    var onScrub: (Double) -> Void = { _ in }
    var onCommit: (Double) -> Void = { _ in }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func fraction(_ event: NSEvent) -> Double {
        guard bounds.width > 0 else { return 0 }
        return Double(min(max(convert(event.locationInWindow, from: nil).x / bounds.width, 0), 1))
    }

    override func mouseDown(with event: NSEvent) { onScrub(fraction(event)) }
    override func mouseDragged(with event: NSEvent) { onScrub(fraction(event)) }
    override func mouseUp(with event: NSEvent) { onCommit(fraction(event)) }
}

struct MusicButton: View {
    let symbol: String
    let size: CGFloat
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size + 18, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(MusicButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }
}

private struct MusicButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.95))
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Компактный вид при смене трека: слева обложка, справа название.
struct MusicCompactLeading: View {
    let artwork: NSImage?

    var body: some View {
        MusicArtwork(image: artwork, size: 22)
    }
}

struct MusicCompactTrailing: View {
    let track: MusicTrack

    var body: some View {
        Text(track.title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 6)
    }
}
