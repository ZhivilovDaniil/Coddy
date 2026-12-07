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
        // Крестик на значке кармана под курсором (координаты окна, начало — сверху слева, как у SwiftUI).
        if model.mode == .open, inside, let content = contentView {
            let p = convertPoint(fromScreen: point)
            model.pocket.pointerMoved(to: CGPoint(x: p.x, y: content.bounds.height - p.y))
        } else {
            model.pocket.pointerMoved(to: nil)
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
