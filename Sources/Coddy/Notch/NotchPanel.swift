import AppKit
import SwiftUI

/// Окно чёлки: без рамки, не забирает фокус, выше меню-бара, на всех рабочих столах.
/// Окно больше выреза (запас под раскрытие). Клики принимает, только когда мышь над чёрной формой,
/// иначе пропускает их насквозь в меню-бар и окна.
@MainActor
final class NotchPanel: NSPanel {
    let model: NotchViewModel
    private let debug: Bool
    private var notch: CGRect = .zero
    private var monitors: [Any] = []

    init(model: NotchViewModel, debug: Bool) {
        self.model = model
        self.debug = debug
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        startMouseTracking()
        startSwipeTracking()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Ставит окно: по центру выреза, верхним краем к краю экрана.
    func place() {
        guard let geometry = NotchGeometry.current() else { return }
        notch = geometry.rect
        let size = NotchLayout.windowSize(notch: notch.size)
        let frame = CGRect(x: notch.midX - size.width / 2, y: notch.maxY - size.height,
                           width: size.width, height: size.height)
        let host = NSHostingView(rootView: NotchView(model: model, notchSize: notch.size, debug: debug))
        host.sizingOptions = []
        contentView = host
        setFrame(frame, display: true)
        orderFrontRegardless()
    }

    // MARK: Мышь

    /// Движения мыши по экрану ловим событиями (разрешения macOS не нужны).
    /// Но когда мышь над самим Coddy, macOS не присылает событий неактивному окну —
    /// поэтому, пока курсор над чёлкой, дополнительно смотрим позицию 60 раз в секунду.
    private func startMouseTracking() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouse() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateMouse() }
            return event
        }) {
            monitors.append(local)
        }
    }

    // MARK: Свайп по страницам

    /// Свайп двумя пальцами по раскрытой чёлке листает страницы. Жесты SwiftUI в неактивной
    /// панели не работают, а прокрутку macOS присылает окну под курсором — её и ловим.
    private var swipeX: CGFloat = 0
    private var swipeY: CGFloat = 0
    private var swipeDone = false
    private var lastWheelTurn = Date.distantPast
    static let swipeThreshold: CGFloat = 36

    private func startSwipeTracking() {
        if let local = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleScroll(event) ?? false }
            return handled ? nil : event
        }) {
            monitors.append(local)
        }
    }

    /// true — событие наше (перелистнули или листаем), дальше его не отдаём.
    private func handleScroll(_ event: NSEvent) -> Bool {
        guard event.window === self, model.mode == .open, let content = contentView else { return false }
        // Инерция после свайпа — не новый свайп.
        if event.momentumPhase != [] { return swipeDone }
        let p = convertPoint(fromScreen: NSEvent.mouseLocation)
        if model.page == .work,
           model.pocket.scrollsHorizontally(at: CGPoint(x: p.x, y: content.bounds.height - p.y)) {
            return false
        }
        if event.phase == [] {
            // Колесо мыши (без фаз): горизонтальная прокрутка, не чаще раза в 0,4 с.
            let dx = event.scrollingDeltaX
            guard abs(dx) > 2, abs(dx) > abs(event.scrollingDeltaY),
                  Date().timeIntervalSince(lastWheelTurn) > 0.4 else { return false }
            lastWheelTurn = Date()
            return model.turnPage(dx < 0 ? 1 : -1)
        }
        if event.phase.contains(.began) {
            swipeX = 0
            swipeY = 0
            swipeDone = false
        }
        swipeX += event.scrollingDeltaX
        swipeY += event.scrollingDeltaY
        if !swipeDone, abs(swipeX) > Self.swipeThreshold, abs(swipeX) > abs(swipeY) * 1.2 {
            // Пальцы влево (содержимое едет влево) — следующая страница.
            swipeDone = true
            model.turnPage(swipeX < 0 ? 1 : -1)
        }
        return swipeDone || abs(swipeX) > abs(swipeY)
    }

    private var pollTimer: Timer?
    private var lastPoint: CGPoint?
    private var lastMode: NotchViewModel.Mode?

    private func updateMouse() {
        let point = NSEvent.mouseLocation
        // Курсор не сдвинулся и чёлка в том же состоянии — делать нечего.
        if point == lastPoint, model.mode == lastMode { return }
        lastPoint = point
        lastMode = model.mode
        let inside = hitRect().contains(point)
        if ignoresMouseEvents == inside { ignoresMouseEvents = !inside }
        model.setHovering(inside)
        if model.mode == .open, notch != .zero {
            // Глаза смотрят в сторону курсора.
            model.follow((point.x - notch.midX) / (NotchLayout.openSize.width * 0.3))
        }
        // Крестик на значке кармана и толстая полоска музыки под курсором (координаты окна, начало — сверху слева, как у SwiftUI).
        if model.mode == .open, inside, let content = contentView {
            let p = convertPoint(fromScreen: point)
            let local = CGPoint(x: p.x, y: content.bounds.height - p.y)
            model.pocket.pointerMoved(to: local)
            model.music.pointerMoved(to: local)
        } else {
            model.pocket.pointerMoved(to: nil)
            model.music.pointerMoved(to: nil)
        }
        // Частая проверка — только пока курсор над чёлкой (над нашим окном macOS не шлёт событий).
        // Ушёл — дальше узнаём из обычных событий мыши.
        let needPolling = inside
        if needPolling, pollTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMouse() }
            }
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
        } else if !needPolling, let timer = pollTimer {
            timer.invalidate()
            pollTimer = nil
        }
    }

    /// Зона чёлки на экране в текущем состоянии.
    private func hitRect() -> CGRect {
        guard notch != .zero else { return .zero }
        let mode = model.mode
        if mode != .open {
            // Закрытая чёлка: весь настоящий вырез плюс запас, чтобы легко попасть мышкой.
            return notch.insetBy(dx: -10, dy: 0).union(
                CGRect(x: notch.minX - 10, y: notch.minY - 6, width: notch.width + 20, height: 6))
                .union(CGRect(x: notch.minX - 10, y: notch.maxY, width: notch.width + 20, height: 4))
        }
        let body = NotchLayout.bodySize(mode, notch: notch.size)
        return CGRect(x: notch.midX - body.width / 2, y: notch.maxY - body.height,
                      width: body.width, height: body.height + 4)
    }
}
