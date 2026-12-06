import SwiftUI

extension ClaudeSession.State {
    var title: String {
        switch self {
        case .ready: "Готов"
        case .working: "Работает"
        case .permission: "Нужно разрешение"
        case .asking: "Ждёт ответа"
        case .done: "Готово"
        case .failed: "Ошибка"
        }
    }

    /// Короткая надпись для строки списка (там мало места).
    var shortTitle: String {
        switch self {
        case .permission, .asking: "Ждёт тебя"
        default: title
        }
    }

    /// Цвет-сигнал: рыжий — ждёт тебя, красный — ошибка, белый — остальное.
    var tint: Color {
        switch self {
        case .permission, .asking: .coddyOrange
        case .failed: .batteryRed
        default: .white
        }
    }
}

/// Карточка Claude в раскрытой панели.
struct ClaudeCard: View {
    let monitor: ClaudeMonitor

    var body: some View {
        let sessions = monitor.visibleSessions()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.coddyOrange)
                Text("Claude")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if sessions.count > 3 {
                    Text("ещё \(sessions.count - 3)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
            if sessions.isEmpty {
                empty
            } else if sessions.count == 1 {
                single(sessions[0])
            } else {
                VStack(spacing: 4) {
                    ForEach(sessions.prefix(3)) { row($0) }
                }
            }
        }
        .onAppear { monitor.refresh() }
    }

    // Нет сессий.
    @ViewBuilder
    private var empty: some View {
        if monitor.hooksInstalled {
            Text("Тихо")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text("сессий нет")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
        } else {
            Text("Не подключён")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text("install-claude-hooks.sh")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // Одна сессия — крупно.
    private func single(_ s: ClaudeSession) -> some View {
        Button { monitor.activate(s) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    ClaudeAppIcon(bundle: s.appBundle, size: 14)
                    Text(s.project)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(s.state.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(s.state.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                ClaudeTime(session: s)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ClaudeRowStyle())
        .help("Открыть окно с сессией")
    }

    // Несколько сессий — строками.
    private func row(_ s: ClaudeSession) -> some View {
        Button { monitor.activate(s) } label: {
            HStack(spacing: 6) {
                ClaudeAppIcon(bundle: s.appBundle, size: 14)
                    .overlay(alignment: .bottomTrailing) {
                        // Точка-сигнал: рыжая — ждёт тебя, красная — ошибка.
                        if s.state.tint != .white {
                            Circle().fill(s.state.tint)
                                .frame(width: 6, height: 6)
                                .overlay(Circle().stroke(Color.black, lineWidth: 1))
                                .offset(x: 2, y: 2)
                        }
                    }
                Text(s.project)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(s.state.shortTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(s.state.tint == .white ? Color.white.opacity(0.55) : s.state.tint)
                    .lineLimit(1)
                ClaudeTime(session: s)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(ClaudeRowStyle())
        .help("Открыть окно с сессией")
    }
}

/// Время у сессии: секундомер, пока работает, иначе — сколько прошло.
/// Тикает только пока карточка на экране (TimelineView живёт вместе с видом).
struct ClaudeTime: View {
    let session: ClaudeSession

    var body: some View {
        if session.state == .working {
            TimelineView(.periodic(from: session.since, by: 1)) { context in
                Text(Self.stopwatch(context.date.timeIntervalSince(session.since)))
                    .monospacedDigit()
            }
        } else {
            TimelineView(.everyMinute) { context in
                Text(Self.ago(context.date.timeIntervalSince(session.since)))
                    .monospacedDigit()
            }
        }
    }

    static func stopwatch(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func ago(_ t: TimeInterval) -> String {
        let m = max(0, Int(t)) / 60
        if m < 1 { return "сейчас" }
        if m < 60 { return "\(m) мин назад" }
        return "\(m / 60) ч назад"
    }
}

private struct ClaudeRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Значок приложения, в котором идёт сессия (VS Code, Терминал, Claude…); нет — искорка Claude.
struct ClaudeAppIcon: View {
    let bundle: String?
    var size: CGFloat = 16

    var body: some View {
        if let icon = ClaudeApps.icon(bundle) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.8, weight: .semibold))
                .foregroundStyle(Color.coddyOrange)
                .frame(width: size, height: size)
        }
    }
}

/// Компактный вид: слева — из какого приложения и проекта событие.
struct ClaudeCompactLeading: View {
    let notice: ClaudeNotice

    var body: some View {
        HStack(spacing: 5) {
            ClaudeAppIcon(bundle: notice.appBundle, size: 16)
            Text(notice.project)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 8)
    }
}

/// Компактный вид: справа что случилось.
struct ClaudeCompactTrailing: View {
    let alert: ClaudeAlert

    var body: some View {
        HStack(spacing: 4) {
            switch alert {
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                Text("Готово")
            case .waiting:
                Text("Ждёт тебя")
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("Ошибка")
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
    }

    private var color: Color {
        switch alert {
        case .done: .white
        case .waiting: .coddyOrange
        case .failed: .batteryRed
        }
    }
}
