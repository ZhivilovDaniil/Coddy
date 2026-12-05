import AppKit
import SwiftUI

/// Вид чёлки. Окно больше выреза; чёрная форма стоит по центру сверху и меняет размер пружиной.
struct NotchView: View {
    let model: NotchViewModel
    /// Размер настоящего выреза.
    let notchSize: CGSize
    let debug: Bool

    var body: some View {
        let mode = model.mode
        let ear = NotchLayout.earRadius(mode)
        let size = NotchLayout.bodySize(mode, notch: notchSize)
        let shape = NotchShape(topRadius: ear, bottomRadius: NotchLayout.bottomRadius(mode))
        let glow = model.glow

        ZStack(alignment: .top) {
            // 1. Чёрное тело + тени. Не обрезается, чтобы тень и рыжий ореол были видны.
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(mode == .open ? 0.5 : 0), radius: 20, y: 8)
                .shadow(color: .coddyOrange.opacity(0.4 * glow), radius: 12)

            // 2. Содержимое — всегда в финальном размере, чёлка лишь «открывает» его.
            //    Так при анимации ничего не сплющивается и не прыгает.
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipShape(shape)

            // 3. Тонкая рыжая кайма при запуске — по бокам и снизу, без линии по краю экрана.
            NotchShape(topRadius: ear, bottomRadius: NotchLayout.bottomRadius(mode), openTop: true)
                .stroke(LinearGradient.coddy, lineWidth: 1)
                .opacity(0.7 * glow)

            if debug { shape.stroke(Color.red, lineWidth: 1) }
        }
        .frame(width: size.width + 2 * ear, height: size.height)
        .contentShape(shape)
        .contextMenu {
            Button("О Coddy") {
                NSApp.activate()
                NSApp.orderFrontStandardAboutPanel(nil)
            }
            Divider()
            Button("Выйти") { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .closed:
            Color.clear.frame(width: 0, height: 0)

        case .greeting:
            let size = NotchLayout.bodySize(.greeting, notch: notchSize)
            header {
                CoddyWordmark(size: 15, shown: model.lettersShown)
            }
            .padding(.horizontal, 16)
            .frame(width: size.width, height: size.height, alignment: .top)
            .transition(.blurFade)

        case .open:
            let size = NotchLayout.bodySize(.open, notch: notchSize)
            VStack(spacing: 0) {
                header {
                    QuitButton()
                }
                .padding(.horizontal, 22)
                WorkspaceView(shown: model.contentShown)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .transition(.blurFade)
        }
    }

    /// Верхняя строка на уровне выреза: глаза слева, справа — переданное (по центру — сам вырез).
    private func header<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            CoddyEyes(height: 12, blink: model.blink, look: model.look)
            Spacer(minLength: notchSize.width)
            trailing()
        }
        .frame(height: notchSize.height)
    }
}

/// Кнопка выключения Coddy в правом углу раскрытой панели.
struct QuitButton: View {
    var body: some View {
        Button {
            NSApp.terminate(nil)
        } label: {
            Image(systemName: "power")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(QuitButtonStyle())
        .help("Выключить Coddy")
    }
}

private struct QuitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 1 : 0.6))
            .background(Circle().fill(Color.white.opacity(configuration.isPressed ? 0.2 : 0.08)))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Рабочее пространство в раскрытой чёлке. Пока — заглушки будущих виджетов.
struct WorkspaceView: View {
    var shown: Bool

    var body: some View {
        HStack(spacing: 10) {
            WorkspaceCard(symbol: "battery.75percent", title: "Батарея", subtitle: "скоро", index: 0, shown: shown)
            WorkspaceCard(symbol: "timer", title: "Таймер", subtitle: "скоро", index: 1, shown: shown)
        }
    }
}

struct WorkspaceCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let index: Int
    var shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
        .opacity(shown ? 1 : 0)
        .blur(radius: shown ? 0 : 6)
        .scaleEffect(shown ? 1 : 0.94, anchor: .top)
        .offset(y: shown ? 0 : -6)
        .animation(.spring(response: 0.45, dampingFraction: 0.8).delay(shown ? Double(index) * 0.06 : 0), value: shown)
    }
}

/// Появление с размытием — мягче, чем просто прозрачность.
private struct BlurFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 8 : 0)
    }
}

extension AnyTransition {
    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(active: true), identity: BlurFade(active: false))
    }
}
