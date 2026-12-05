import SwiftUI

/// Экран мониторинга в раскрытой панели: строка о Маке и четыре плитки.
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
                WorkspaceCard(index: 0, shown: shown, padding: 11) { cpuTile }
                WorkspaceCard(index: 1, shown: shown, padding: 11) { memoryTile }
                WorkspaceCard(index: 2, shown: shown, padding: 11) { networkTile }
                WorkspaceCard(index: 3, shown: shown, padding: 11) { diskTile }
            }
        }
        // Считаем только пока экран на виду.
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
    }

    private var cpuTile: some View {
        SystemTile(title: "Процессор") {
            Text(monitor.cpu.map { "\(Int($0.rounded()))%" } ?? "—")
                .tileValue()
            LoadBar(percent: monitor.cpu ?? 0)
        } detail: {
            if let top = monitor.topProcess {
                Text("\(top.name) \(Int(top.percent.rounded()))%")
            } else {
                Text("считаем…")
            }
        }
    }

    private var memoryTile: some View {
        SystemTile(title: "Память") {
            HStack(spacing: 5) {
                Circle().fill(pressureColor).frame(width: 7, height: 7)
                Text(pressureTitle).tileValue(size: 17)
            }
        } detail: {
            Text("\(Self.gb(monitor.memoryUsed)) из \(Self.gb(monitor.memoryTotal)) ГБ")
        }
    }

    private var networkTile: some View {
        let net = monitor.network
        return SystemTile(title: net.tileTitle) {
            HStack(spacing: 5) {
                Image(systemName: net.symbol, variableValue: net.signalLevel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(net.tint)
                Text(net.title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(net.measuring ? Color.white.opacity(0.6) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            VStack(alignment: .leading, spacing: 1) {
                Label(Self.speed(monitor.download), systemImage: "arrow.down")
                Label(Self.speed(monitor.upload), systemImage: "arrow.up")
                    .foregroundStyle(.white.opacity(0.6))
            }
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .labelStyle(TightLabelStyle())
            .foregroundStyle(.white)
        } detail: {
            Text(net.detail).monospacedDigit()
        }
        .help(net.help)
    }

    private var diskTile: some View {
        SystemTile(title: "Диск") {
            Text(Self.diskSize(monitor.diskFree)).tileValue(size: 20)
        } detail: {
            Text("свободно из \(Self.diskSize(monitor.diskTotal))")
        }
    }

    private var pressureTitle: String {
        switch monitor.pressure {
        case .normal: "Норма"
        case .warning: "Высокое"
        case .critical: "Мало"
        }
    }

    private var pressureColor: Color {
        switch monitor.pressure {
        case .normal: .batteryGreen
        case .warning: .batteryYellow
        case .critical: .batteryRed
        }
    }

    // MARK: Форматирование

    static func gb(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1_073_741_824
        return value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    static func speed(_ bytesPerSecond: Double?) -> String {
        guard let b = bytesPerSecond else { return "—" }
        if b >= 1_000_000 { return String(format: "%.1f МБ/с", b / 1_000_000).replacingOccurrences(of: ".", with: ",") }
        if b >= 1_000 { return "\(Int(b / 1_000)) КБ/с" }
        return "\(Int(b)) Б/с"
    }

    static func diskSize(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000  // диски считаются в десятичных ГБ, как в Finder
        if gb >= 1000 { return String(format: "%.1f ТБ", gb / 1000).replacingOccurrences(of: ".", with: ",") }
        return "\(Int(gb.rounded())) ГБ"
    }
}

/// Плитка: заголовок, значение и мелкая подпись снизу.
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
                .truncationMode(.middle)
                .minimumScaleFactor(0.85)
                .padding(.top, 6)
        }
    }
}

private extension Text {
    func tileValue(size: CGFloat = 22) -> some View {
        self.font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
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
