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

/// Фирменная надпись «Coddy»: скруглённый SF, рыжий градиент. Печатается как на машинке:
/// буквы появляются по одной слева направо, за ними мигает рыжий курсор.
struct CoddyWordmark: View {
    var size: CGFloat = 15
    /// Сколько букв напечатано.
    var shown: Int
    /// Курсор виден.
    var caret = false

    var body: some View {
        let font = Font.system(size: size, weight: .heavy, design: .rounded)
        ZStack(alignment: .leading) {
            // Невидимое полное слово держит ширину, чтобы надпись не прыгала при печати.
            Text(String(NotchViewModel.wordmark)).font(font).opacity(0)
            HStack(spacing: 1) {
                Text(String(NotchViewModel.wordmark.prefix(shown)))
                    .font(font)
                    .foregroundStyle(LinearGradient.coddy)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.coddyOrange)
                    .frame(width: 2, height: size * 0.95)
                    .opacity(caret ? 1 : 0)
            }
        }
        .fixedSize()
    }
}
