import SwiftUI

extension Color {
    static let batteryGreen = Color(red: 0.20, green: 0.84, blue: 0.35)
    static let batteryRed = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let batteryYellow = Color(red: 1.0, green: 0.80, blue: 0.0)
}

extension BatteryMonitor {
    /// Цвет-сигнал: зелёный — заряжается/от сети, красный — мало, жёлтый — энергосбережение, белый — обычно.
    var tint: Color {
        if !hasBattery { return .white }
        if isCharging || (isPluggedIn && isCharged) { return .batteryGreen }
        if !isPluggedIn && percent <= 20 { return .batteryRed }
        if lowPowerMode { return .batteryYellow }
        return .white
    }

    /// Строка состояния для карточки.
    var statusText: String {
        if !hasBattery { return "Питание от сети" }
        if isPluggedIn && isCharged { return "Заряжено · от сети" }
        if isCharging {
            guard let m = minutesToFull else { return "Заряжается · считаем…" }
            return "Заряжается · до полной \(Self.format(m))"
        }
        if isPluggedIn { return "От сети · не заряжается" }
        guard let m = minutesToEmpty else { return "От батареи · считаем…" }
        return "От батареи · ~\(Self.format(m))"
    }

    static func format(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) мин" }
        return m == 0 ? "\(h) ч" : String(format: "%d ч %02d мин", h, m)
    }
}

/// Значок батареи: корпус, «носик» и заливка по уровню.
struct BatteryGlyph: View {
    var percent: Int
    var tint: Color
    var width: CGFloat = 24

    var body: some View {
        let height = width * 0.48
        let corner = height * 0.32
        let inset = max(1.5, width * 0.07)
        HStack(spacing: width * 0.04) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Color.white.opacity(0.4), lineWidth: max(1, width * 0.045))
                GeometryReader { geo in
                    let fill = max(0, min(1, Double(percent) / 100))
                    RoundedRectangle(cornerRadius: corner - inset * 0.6, style: .continuous)
                        .fill(tint)
                        .frame(width: max(height * 0.18, (geo.size.width) * fill))
                }
                .padding(inset)
            }
            .frame(width: width, height: height)
            Capsule()
                .fill(Color.white.opacity(0.4))
                .frame(width: width * 0.06, height: height * 0.36)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: percent)
    }
}

/// Карточка батареи в раскрытой панели.
struct BatteryCard: View {
    let battery: BatteryMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    BatteryGlyph(percent: battery.hasBattery ? battery.percent : 100, tint: battery.tint, width: 34)
                    if battery.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 1)
                            .offset(x: -1.5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                if battery.hasBattery {
                    EcoButton(on: battery.lowPowerMode)
                }
                Spacer(minLength: 0)
                if battery.hasBattery {
                    Text("\(battery.percent)%")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: Double(battery.percent)))
                }
            }
            Spacer(minLength: 0)
            Text(battery.statusText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(battery.tint == .white ? Color.white.opacity(0.55) : battery.tint.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: battery.isCharging)
    }
}

/// Компактный вид в чёлке во время события: слева значок, справа текст.
struct BatteryCompactLeading: View {
    let event: BatteryEvent
    let battery: BatteryMonitor

    var body: some View {
        if case .lowPower(let on) = event {
            HStack(spacing: 4) {
                Image(systemName: on ? "leaf.fill" : "leaf")
                Text("Эко")
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.batteryYellow : .white)
        } else {
            batteryBody
        }
    }

    private var batteryBody: some View {
        HStack(spacing: 5) {
            if event == .pluggedIn {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.batteryGreen)
            }
            BatteryGlyph(percent: battery.percent, tint: tint, width: 24)
        }
    }

    private var tint: Color {
        switch event {
        case .pluggedIn, .full: .batteryGreen
        case .low: .batteryRed
        case .unplugged: battery.lowPowerMode ? .batteryYellow : .white
        case .lowPower(let on): on ? .batteryYellow : .white
        }
    }
}

struct BatteryCompactTrailing: View {
    let event: BatteryEvent
    let battery: BatteryMonitor

    var body: some View {
        Group {
            if case .lowPower(let on) = event {
                Text(on ? "Вкл" : "Выкл")
            } else if event == .full {
                Text("Заряжено")
            } else {
                Text("\(battery.percent)%").monospacedDigit()
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(color)
    }

    private var color: Color {
        switch event {
        case .pluggedIn, .full: .batteryGreen
        case .low: .batteryRed
        case .unplugged: .white
        case .lowPower(let on): on ? .batteryYellow : .white
        }
    }
}

/// Кнопка энергорежима в карточке батареи: листик, жёлтый — когда включён.
struct EcoButton: View {
    var on: Bool

    var body: some View {
        Button {
            PowerMode.toggle()
        } label: {
            Image(systemName: on ? "leaf.fill" : "leaf")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(EcoButtonStyle(on: on))
        .help(on ? "Выключить энергосбережение" : "Включить энергосбережение")
    }
}

private struct EcoButtonStyle: ButtonStyle {
    var on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.7))
            .background(Circle().fill(on ? Color.batteryYellow : Color.white.opacity(configuration.isPressed ? 0.2 : 0.1)))
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: on)
    }
}
