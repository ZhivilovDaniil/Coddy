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
        let side = mode == .compact ? (model.event?.sideWidth ?? NotchLayout.sideWidth) : NotchLayout.sideWidth
        let size = NotchLayout.bodySize(mode, notch: notchSize, side: side)
        let shape = NotchShape(topRadius: ear, bottomRadius: NotchLayout.bottomRadius(mode))

        ZStack(alignment: .top) {
            // 1. Чёрное тело + тень. Не обрезается, чтобы тень была видна.
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(mode == .open ? 0.5 : 0), radius: 20, y: 8)

            // 2. Содержимое — всегда в финальном размере, чёлка лишь «открывает» его.
            //    Так при анимации ничего не сплющивается и не прыгает.
            //    ZStack + compositingGroup: обрезка действует и на появляющиеся/исчезающие виды,
            //    иначе на переходах они рисуются за пределами чёлки.
            ZStack(alignment: .top) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .compositingGroup()
                .clipShape(shape)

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
            sides {
                CoddyEyes(height: 12, blink: model.blink, look: model.look)
            } trailing: {
                CoddyWordmark(size: 15, shown: model.lettersShown, caret: model.caretOn)
            }
            .transition(.sideContent)

        case .compact:
            switch model.event {
            case .battery(let event):
                sides {
                    BatteryCompactLeading(event: event, battery: model.battery)
                } trailing: {
                    BatteryCompactTrailing(event: event, battery: model.battery)
                }
                .id(model.event)
                .transition(.sideContent)
            case .claude(let notice):
                sides(width: NotchLayout.sideWidthWide) {
                    ClaudeCompactLeading(notice: notice)
                } trailing: {
                    ClaudeCompactTrailing(alert: notice.alert)
                }
                .id(model.event)
                .transition(.sideContent)
            case .limit(let alert):
                sides(width: NotchLayout.sideWidthWide) {
                    LimitCompactLeading(alert: alert)
                } trailing: {
                    LimitCompactTrailing(alert: alert)
                }
                .id(model.event)
                .transition(.sideContent)
            case nil:
                EmptyView()
            }

        case .open:
            let size = NotchLayout.bodySize(.open, notch: notchSize)
            VStack(spacing: 0) {
                header {
                    HStack(spacing: 8) {
                        SystemButton(active: model.showingSystem) { model.toggleSystem() }
                        QuitButton()
                    }
                }
                .padding(.horizontal, 22)
                ZStack {
                    if model.showingSystem {
                        SystemView(monitor: model.system)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    } else {
                        WorkspaceView(battery: model.battery, claude: model.claude)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            // Растёт той же пружиной, что и чёлка (одна анимация на всё); при закрытии гаснет сразу.
            .transition(.panelContent)
        }
    }

    /// Компактная раскладка: левая зона | место под вырезом | правая зона.
    /// Содержимое каждой зоны стоит по её центру и не заходит под вырез.
    private func sides<L: View, R: View>(width: CGFloat = NotchLayout.sideWidth,
                                         @ViewBuilder leading: () -> L,
                                         @ViewBuilder trailing: () -> R) -> some View {
        HStack(spacing: 0) {
            leading().frame(width: width)
            Color.clear.frame(width: notchSize.width)
            trailing().frame(width: width)
        }
        .frame(height: notchSize.height)
    }

    /// Верхняя строка на уровне выреза: глаза слева, справа — переданное (по центру — сам вырез).
    private func header<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            CoddyEyes(height: 12, blink: model.blink, look: model.look)
            ThermalBadge(thermal: model.thermal)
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
        .buttonStyle(HeaderButtonStyle())
        .help("Выключить Coddy")
    }
}

/// Рабочее пространство в раскрытой чёлке.
struct WorkspaceView: View {
    let battery: BatteryMonitor
    let claude: ClaudeMonitor

    var body: some View {
        HStack(spacing: 10) {
            WorkspaceCard {
                BatteryCard(battery: battery)
            }
            WorkspaceCard {
                ClaudeCard(monitor: claude)
            }
        }
    }
}

/// Карточка рабочего пространства: фон.
struct WorkspaceCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
    }
}

/// Рост содержимого раскрытой панели вместе с чёлкой. progress идёт 0 → 1 той же пружиной,
/// что и размер чёлки, поэтому содержимое не может её обогнать — даже при быстром наведении.
private struct PanelGrow: ViewModifier, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, progress)
        content
            .scaleEffect(x: 0.6 + 0.4 * p, y: 0.4 + 0.6 * p, anchor: .top)
            // Первую треть пути почти не видно, к концу раскрытия — чётко.
            .opacity(min(1, max(0, (p - 0.3) / 0.6)))
            .blur(radius: max(0, 1 - p) * 8)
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

    /// Содержимое раскрытой панели: растёт с чёлкой в её же анимации, при закрытии быстро гаснет.
    static var panelContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: PanelGrow(progress: 0), identity: PanelGrow(progress: 1)),
            removal: .opacity.animation(.easeIn(duration: 0.1))
        )
    }

    /// Содержимое по бокам выреза: появляется, когда чёлка уже раздвинулась, исчезает раньше, чем она сожмётся.
    static var sideContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: SideFade(active: true), identity: SideFade(active: false))
                .animation(.easeOut(duration: 0.22).delay(0.16)),
            removal: .opacity.animation(.easeIn(duration: 0.1))
        )
    }
}

private struct SideFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 2 : 0)
            .scaleEffect(active ? 0.9 : 1)
    }
}
