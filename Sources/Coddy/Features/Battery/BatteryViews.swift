import SwiftUI

extension Color {
    static let batteryGreen = Color(red: 0.20, green: 0.84, blue: 0.35)
    static let batteryRed = Color(red: 1.0, green: 0.27, blue: 0.23)
    /// Сейчас — только для нагрева «Тепло».
    static let batteryYellow = Color(red: 1.0, green: 0.80, blue: 0.0)
}

extension BatteryMonitor {
    /// Цвет-сигнал: зелёный — заряжается/от сети, красный — мало, белый — обычно.
    var tint: Color {
        if !hasBattery { return .white }
        if isCharging || (isPluggedIn && isCharged) { return .batteryGreen }
        if !isPluggedIn && percent <= 20 { return .batteryRed }
        return .white
    }

    /// Полная строка состояния — подсказка при наведении на батарею в шапке.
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

    /// Короткое время для шапки: «2:40» от батареи (сколько осталось), до полной — при зарядке.
    /// nil — показывать нечего (ещё считается, полная, от сети без зарядки).
    var shortTime: String? {
        if !hasBattery || isCharged { return nil }
        let minutes = isCharging ? minutesToFull : (isPluggedIn ? nil : minutesToEmpty)
        guard let minutes else { return nil }
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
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

/// Батарея в шапке раскрытой панели: значок, процент, время.
/// `showTime: false` — короткий вариант, если слева от выреза мало места.
struct BatteryHeaderBadge: View {
    let battery: BatteryMonitor
    var showTime = true

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 5) {
                ZStack {
                    BatteryGlyph(percent: battery.percent, tint: battery.tint, width: 22)
                    if battery.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.7), radius: 0.5)
                            .offset(x: -1)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text("\(battery.percent)%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(battery.tint == .batteryRed ? Color.batteryRed : .white)
                    .contentTransition(.numericText(value: Double(battery.percent)))
                if showTime, let time = battery.shortTime {
                    Text(time)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.5))
                }
            }
            .fixedSize()
            .help(battery.statusText)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: battery.isCharging)
        }
    }
}

/// Компактный вид в чёлке во время события: слева значок, справа текст.
struct BatteryCompactLeading: View {
    let event: BatteryEvent
    let battery: BatteryMonitor

    var body: some View {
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
        case .unplugged: .white
        }
    }
}

struct BatteryCompactTrailing: View {
    let event: BatteryEvent
    let battery: BatteryMonitor

    var body: some View {
        Group {
            if event == .full {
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
        }
    }
}
