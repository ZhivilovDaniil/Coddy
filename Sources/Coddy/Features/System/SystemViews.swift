import SwiftUI

/// Экран мониторинга в раскрытой панели: строка о Маке и четыре плитки.
/// Каждая плитка — отдельный вид и читает только свои значения: обновилась сеть —
/// перерисовалась только плитка Wi-Fi, а не весь экран.
struct SystemView: View {
    let monitor: SystemMonitor
    var shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(monitor.macInfo)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .padding(.horizontal, 4)
            HStack(spacing: 8) {
                WorkspaceCard(index: 0, shown: shown, padding: 11) { CPUTile(monitor: monitor) }
                WorkspaceCard(index: 1, shown: shown, padding: 11) { MemoryTile(monitor: monitor) }
                WorkspaceCard(index: 2, shown: shown, padding: 11) { NetworkTile(monitor: monitor) }
                WorkspaceCard(index: 3, shown: shown, padding: 11) { DiskTile(monitor: monitor) }
            }
        }
        // Считаем только пока экран на виду.
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
    }
}

struct CPUTile: View {
    let monitor: SystemMonitor

    var body: some View {
        SystemTile(title: "Процессор") {
            Text(monitor.cpuPercent.map { "\($0)%" } ?? "—")
                .tileValue()
            LoadBar(percent: Double(monitor.cpuPercent ?? 0))
        } detail: {
            // Имя может обрезаться, процент — никогда.
            let text = monitor.topProcessText ?? "считаем…"
            if let space = text.lastIndex(of: " "), text.hasSuffix("%") {
                HStack(spacing: 3) {
                    Text(text[..<space])
                    Text(text[text.index(after: space)...]).monospacedDigit().fixedSize()
                }
            } else {
                Text(text)
            }
        }
    }
}

struct MemoryTile: View {
    let monitor: SystemMonitor

    var body: some View {
        SystemTile(title: "Память") {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title).tileValue(size: 17)
            }
        } detail: {
            Text(monitor.memoryText)
        }
    }

    private var title: String {
        switch monitor.pressure {
        case .normal: "Норма"
        case .warning: "Высокое"
        case .critical: "Мало"
        }
    }

    private var color: Color {
        switch monitor.pressure {
        case .normal: .batteryGreen
        case .warning: .batteryYellow
        case .critical: .batteryRed
        }
    }
}

struct NetworkTile: View {
    let monitor: SystemMonitor

    var body: some View {
        let net = monitor.network
        SystemTile(title: net.tileTitle) {
            HStack(spacing: 5) {
                Image(systemName: net.symbol, variableValue: net.signalLevel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(net.tint)
                    .frame(width: 16)  // разные иконки (Wi-Fi, кабель) — одна ширина
                Text(net.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(net.measuring ? Color.white.opacity(0.6) : .white)
                    .lineLimit(1)
            }
            NetworkSpeeds(monitor: monitor)
        } detail: {
            Text(net.detail).monospacedDigit()
        }
        .help(net.help)
    }
}

/// Скорости — отдельно: меняются каждую секунду, а оценка Wi-Fi — редко.
struct NetworkSpeeds: View {
    let monitor: SystemMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(monitor.downloadText, systemImage: "arrow.down")
            Label(monitor.uploadText, systemImage: "arrow.up")
                .foregroundStyle(.white.opacity(0.6))
        }
        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .labelStyle(TightLabelStyle())
        .foregroundStyle(.white)
    }
}

struct DiskTile: View {
    let monitor: SystemMonitor

    var body: some View {
        SystemTile(title: "Диск · свободно") {
            Text(monitor.diskFreeText).tileValue(size: 20)
        } detail: {
            Text("из \(monitor.diskTotalText)")
        }
    }
}

/// Плитка: заголовок, значение и мелкая подпись снизу.
/// Все четыре плитки строго одной ширины и ничего внутри не меняет размер шрифта на лету:
/// когда меняется текст, меняются только символы — соседние элементы стоят на месте.
struct SystemTile<Value: View, Detail: View>: View {
    let title: String
    @ViewBuilder var value: Value
    @ViewBuilder var detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6) { value }
            detail
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.top, 6)
        }
        // minWidth 0 — ширину плитки задаёт только место в ряду, а не длина текста,
        // поэтому все четыре всегда равны и не «дышат».
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}

private extension Text {
    func tileValue(size: CGFloat = 22) -> some View {
        self.font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
    }
}

/// Тонкая полоска загрузки: белая, рыжая выше 70%, красная выше 90%.
/// Без анимации: обновление раз в секунду с анимацией стоило ~10% процессора.
struct LoadBar: View {
    var percent: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * min(1, percent / 100)))
            }
        }
        .frame(height: 4)
    }

    private var color: Color {
        if percent > 90 { return .batteryRed }
        if percent > 70 { return .coddyOrange }
        return .white
    }
}

/// Кнопка мониторинга в шапке панели, рядом с ⏻.
struct SystemButton: View {
    var active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(HeaderButtonStyle(active: active))
        .help(active ? "Назад к виджетам" : "Мониторинг системы")
    }
}

/// Круглая кнопка шапки: активная — белая заливка.
struct HeaderButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(active ? Color.black : .white.opacity(configuration.isPressed ? 1 : 0.6))
            .background(Circle().fill(active ? Color.white.opacity(0.9) : Color.white.opacity(configuration.isPressed ? 0.2 : 0.08)))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: active)
    }
}
