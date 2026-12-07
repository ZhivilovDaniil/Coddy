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
        // Файлы можно бросить на всю чёлку: она раскроется и положит их в карман.
        .onDrop(of: [.fileURL], delegate: PocketDropDelegate(model: model))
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
            case .music(let track):
                sides(width: NotchLayout.sideWidthWide) {
                    MusicCompactLeading(artwork: model.music.artwork)
                } trailing: {
                    MusicCompactTrailing(track: track)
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
                    HStack(spacing: 10) {
                        PageDots(page: model.page) { model.setPage($0) }
                        QuitButton()
                    }
                }
                .padding(.horizontal, NotchLayout.headerInset)
                // Карусель: на экране только текущая страница (мониторинг и прогресс музыки
                // работают, только пока их видно), соседняя приезжает сбоку.
                ZStack {
                    switch model.page {
                    case .work:
                        WorkspaceView(pocket: model.pocket, claude: model.claude, dropTarget: model.fileDragOver,
                                      onPocketDragOut: { model.pocketDragStarted() })
                            .transition(pageTransition)
                    case .music:
                        MusicPage(music: model.music)
                            .transition(pageTransition)
                    case .system:
                        SystemView(monitor: model.system)
                            .transition(pageTransition)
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

    /// Новая страница приезжает с той стороны, куда листают, старая уезжает в другую.
    private var pageTransition: AnyTransition {
        let forward = model.pageDirection > 0
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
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

    /// Верхняя строка на уровне выреза: слева глаза, нагрев и батарея, справа — переданное
    /// (по центру — сам вырез). Левая часть строго в своей зоне: не влезает — убираем слово
    /// у градусника, потом время батареи, но под вырез не заходим.
    private func header<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        let inner = NotchLayout.bodySize(.open, notch: notchSize).width - 2 * NotchLayout.headerInset
        let side = (inner - notchSize.width) / 2
        return HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                headerLeading(thermalTitle: true, batteryTime: true)
                headerLeading(thermalTitle: false, batteryTime: true)
                headerLeading(thermalTitle: false, batteryTime: false)
            }
            .frame(width: side, alignment: .leading)
            Color.clear.frame(width: notchSize.width)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                trailing()
            }
            .frame(width: side)
        }
        .frame(height: notchSize.height)
    }

    private func headerLeading(thermalTitle: Bool, batteryTime: Bool) -> some View {
        HStack(spacing: 10) {
            CoddyEyes(height: 12, blink: model.blink, look: model.look)
            ThermalBadge(thermal: model.thermal, showTitle: thermalTitle)
            BatteryHeaderBadge(battery: model.battery, showTime: batteryTime)
        }
        .fixedSize()
    }
}

/// Точки страниц карусели в шапке: текущая — белая; клик — перейти.
struct PageDots: View {
    let page: NotchViewModel.Page
    var select: (NotchViewModel.Page) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(NotchViewModel.Page.allCases, id: \.self) { p in
                Button { select(p) } label: {
                    Circle()
                        .fill(Color.white.opacity(p == page ? 0.95 : 0.3))
                        .frame(width: 6, height: 6)
                        .frame(width: 14, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(p.title)
            }
        }
        .animation(.easeOut(duration: 0.2), value: page)
    }
}

extension NotchViewModel.Page {
    var title: String {
        switch self {
        case .work: "Карман и Claude"
        case .music: "Музыка"
        case .system: "Мониторинг"
        }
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
    let pocket: PocketStore
    let claude: ClaudeMonitor
    var dropTarget = false
    var onPocketDragOut: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            WorkspaceCard(highlight: dropTarget) {
                PocketCard(pocket: pocket, dropTarget: dropTarget, onDragOut: onPocketDragOut)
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
    /// Рыжая рамка: сюда можно бросить файлы.
    var highlight = false
    @ViewBuilder var content: Content

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(card.fill(highlight ? Color.coddyOrange.opacity(0.14) : Color.white.opacity(0.07)))
            .overlay(card.strokeBorder(Color.coddyOrange.opacity(highlight ? 0.9 : 0), lineWidth: 1.5))
            .animation(.easeOut(duration: 0.15), value: highlight)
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
