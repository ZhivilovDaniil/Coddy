import SwiftUI

extension Color {
    /// Фирменный рыжий Coddy — #FF7A1A.
    static let coddyOrange = Color(red: 1.0, green: 0.478, blue: 0.102)
    static let coddyOrangeLight = Color(red: 1.0, green: 0.69, blue: 0.29)  // #FFB04A
    static let coddyOrangeDeep = Color(red: 1.0, green: 0.40, blue: 0.05)   // #FF660D
}

extension LinearGradient {
    /// Фирменный градиент Coddy: светло-рыжий сверху, глубокий рыжий снизу.
    static let coddy = LinearGradient(
        colors: [.coddyOrangeLight, .coddyOrange, .coddyOrangeDeep],
        startPoint: .top, endPoint: .bottom
    )
}

/// Глаза Coddy — две рыжие капсулы. Моргание и взгляд задаёт модель
/// (`@State` в сборке без Xcode недоступен).
struct CoddyEyes: View {
    var height: CGFloat = 12
    var blink = false
    /// -1 влево, 0 прямо, 1 вправо.
    var look: CGFloat = 0

    var body: some View {
        HStack(spacing: height * 0.42) {
            eye
            eye
        }
        .offset(x: look * height * 0.38)
        .shadow(color: .coddyOrange.opacity(0.55), radius: 4)
    }

    private var eye: some View {
        Capsule()
            .fill(LinearGradient.coddy)
            .frame(width: height * 0.52, height: height)
            .scaleEffect(x: 1, y: blink ? 0.1 : 1)
    }
}

/// Фирменная надпись «Coddy»: скруглённый SF, рыжий градиент, буквы появляются по одной.
struct CoddyWordmark: View {
    var size: CGFloat = 15
    /// Сколько букв видно.
    var shown: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(NotchViewModel.wordmark.enumerated()), id: \.offset) { index, letter in
                let visible = index < shown
                Text(String(letter))
                    .font(.system(size: size, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient.coddy)
                    .opacity(visible ? 1 : 0)
                    .blur(radius: visible ? 0 : 4)
                    .scaleEffect(visible ? 1 : 0.4, anchor: .bottom)
                    .offset(y: visible ? 0 : size * 0.45)
            }
        }
        .shadow(color: .coddyOrange.opacity(0.35), radius: 6)
        .fixedSize()
    }
}
