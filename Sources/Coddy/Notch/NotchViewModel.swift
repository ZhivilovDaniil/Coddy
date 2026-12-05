import Observation
import SwiftUI

/// Состояние чёлки и все её анимации.
@MainActor
@Observable
final class NotchViewModel {
    enum Mode { case closed, greeting, open }

    static let wordmark = Array("Coddy")

    private(set) var mode: Mode = .closed
    /// Глаза закрыты (момент моргания).
    private(set) var blink = false
    /// Куда смотрят глаза: -1 влево, 0 прямо, 1 вправо.
    private(set) var look: CGFloat = 0
    /// Сколько букв надписи «Coddy» уже показано (только в приветствии).
    private(set) var lettersShown = 0
    /// Рыжее свечение чёлки при запуске: 0 — нет, 1 — полностью.
    private(set) var glow: Double = 0
    /// Карточки раскрытой панели видны (появляются чуть позже самой панели).
    private(set) var contentShown = false

    private var greetTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?

    private let openSpring = Animation.spring(response: 0.5, dampingFraction: 0.8)
    private let closeSpring = Animation.spring(response: 0.42, dampingFraction: 0.95)

    // MARK: Приветствие

    /// При запуске: чёлка раздвигается, буквы «Coddy» появляются по одной, глаза оглядываются и моргают.
    func greet() {
        greetTask?.cancel()
        greetTask = Task {
            guard await pause(350) else { return }
            withAnimation(.easeOut(duration: 0.9)) { glow = 1 }
            withAnimation(openSpring) { mode = .greeting }
            guard await pause(180) else { return }
            await revealLetters(step: 75)

            guard await pause(250) else { return }
            withAnimation(.easeInOut(duration: 0.3)) { look = -1 }
            guard await pause(500) else { return }
            withAnimation(.easeInOut(duration: 0.4)) { look = 1 }
            guard await pause(550) else { return }
            withAnimation(.easeInOut(duration: 0.3)) { look = 0 }
            guard await pause(280) else { return }
            await blinkOnce()

            guard await pause(350) else { return }
            withAnimation(.easeInOut(duration: 0.9)) { glow = 0 }
            guard await pause(450) else { return }
            withAnimation(closeSpring) {
                mode = .closed
                lettersShown = 0
            }
        }
    }

    // MARK: Наведение

    /// Мышь зашла в чёлку или вышла из неё.
    func setHovering(_ inside: Bool) {
        if inside {
            closeTask?.cancel()
            closeTask = nil
            guard mode != .open, openTask == nil else { return }
            openTask = Task {
                // Короткая пауза «намерения»: мышь, пролетевшая мимо, чёлку не открывает.
                guard await pause(60) else { return }
                open()
            }
        } else {
            if mode != .open {
                openTask?.cancel()
                openTask = nil
                return
            }
            guard closeTask == nil else { return }
            closeTask = Task {
                // Небольшая задержка: случайно выскочившая мышь не захлопывает панель.
                guard await pause(300) else { return }
                close()
                closeTask = nil
            }
        }
    }

    /// Глаза следят за курсором: позиция курсора относительно центра чёлки, от -1 до 1.
    func follow(_ x: CGFloat) {
        guard mode == .open, !blink else { return }
        let target = max(-1, min(1, x))
        guard abs(target - look) > 0.02 else { return }
        withAnimation(.easeOut(duration: 0.14)) { look = target }
    }

    private func open() {
        greetTask?.cancel()
        lettersShown = 0
        if glow > 0 { withAnimation(.easeOut(duration: 0.4)) { glow = 0 } }
        withAnimation(openSpring) { mode = .open }
        openTask = Task {
            guard await pause(80) else { return }
            contentShown = true
            openTask = nil
        }
        startIdle()
    }

    private func close() {
        openTask?.cancel()
        openTask = nil
        idleTask?.cancel()
        idleTask = nil
        contentShown = false
        withAnimation(closeSpring) {
            mode = .closed
            look = 0
            blink = false
        }
    }

    /// Пока панель открыта — спокойные моргания раз в несколько секунд.
    private func startIdle() {
        idleTask?.cancel()
        idleTask = Task {
            guard await pause(450) else { return }
            await blinkOnce()
            while !Task.isCancelled {
                guard await pause(Int.random(in: 3200...6500)) else { return }
                await blinkOnce()
                // Иногда — двойное моргание, чтобы не было механически.
                if Int.random(in: 0..<4) == 0 {
                    guard await pause(160) else { return }
                    await blinkOnce()
                }
            }
        }
    }

    // MARK: Помощники

    private func revealLetters(step: Int) async {
        for i in 1...Self.wordmark.count {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.62)) { lettersShown = i }
            guard await pause(step) else { return }
        }
    }

    private func blinkOnce() async {
        withAnimation(.easeInOut(duration: 0.07)) { blink = true }
        _ = await pause(100)
        withAnimation(.easeInOut(duration: 0.1)) { blink = false }
    }

    /// Пауза; false — если задачу отменили.
    private func pause(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }
}
