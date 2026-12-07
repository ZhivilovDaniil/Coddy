import Observation
import SwiftUI

/// Событие, которое чёлка показывает сама в компактном виде.
enum NotchEvent: Hashable {
    case battery(BatteryEvent)
    case claude(ClaudeNotice)
    case limit(ClaudeLimitAlert)
    case music(MusicTrack)

    /// Сколько показывать, мс.
    var duration: Int {
        switch self {
        case .battery(.unplugged): 2200
        case .battery(.low): 4000
        case .battery: 2600
        case .claude(let n): n.alert == .done ? 3000 : 4500
        case .limit: 4500
        case .music: 3000
        }
    }

    /// Ширина боковых зон компактного вида.
    var sideWidth: CGFloat {
        switch self {
        case .battery: NotchLayout.sideWidth
        case .claude, .limit, .music: NotchLayout.sideWidthWide
        }
    }

    /// События одного источника заменяют друг друга (кабель → «Заряжено»; новое состояние той же сессии),
    /// разных — идут по очереди (батарея и Claude, две разные сессии Claude).
    func sameSource(as other: NotchEvent) -> Bool {
        switch (self, other) {
        case (.battery, .battery), (.limit, .limit), (.music, .music): true
        case (.claude(let a), .claude(let b)): a.session == b.session
        default: false
        }
    }
}

/// Состояние чёлки и все её анимации.
@MainActor
@Observable
final class NotchViewModel {
    enum Mode { case closed, greeting, compact, open }

    static let wordmark = Array("Coddy")

    let battery: BatteryMonitor
    let claude: ClaudeMonitor
    let system = SystemMonitor()
    let thermal = ThermalMonitor()
    let pocket = PocketStore()
    let music = NowPlayingClient()
    /// Страницы карусели в раскрытой чёлке (листаются свайпом).
    enum Page: Int, CaseIterable { case work, music, system }
    private(set) var page: Page = .work
    /// Куда листали последний раз: 1 — вперёд (новая страница приезжает справа), -1 — назад.
    private(set) var pageDirection = 1
    /// Над чёлкой держат файлы — карман подсвечен.
    private(set) var fileDragOver = false

    private(set) var mode: Mode = .closed
    /// Панель не закрывается сама (только для проверки: флаг запуска --open).
    @ObservationIgnored var pinnedOpen = false
    /// Событие, которое сейчас показывает компактный вид.
    private(set) var event: NotchEvent?
    /// События, ждущие своей очереди, пока показывается другое.
    @ObservationIgnored private var pending: [NotchEvent] = []
    static let maxPending = 3
    /// Глаза закрыты (момент моргания).
    private(set) var blink = false
    /// Куда смотрят глаза: -1 влево, 0 прямо, 1 вправо.
    private(set) var look: CGFloat = 0
    /// Сколько букв надписи «Coddy» уже показано (только в приветствии).
    private(set) var lettersShown = 0
    /// Курсор печатной машинки в приветствии: виден ли сейчас (мигает).
    private(set) var caretOn = false

    private var greetTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var compactTask: Task<Void, Never>?

    init(battery: BatteryMonitor, claude: ClaudeMonitor) {
        self.battery = battery
        self.claude = claude
    }

    private let openSpring = Animation.spring(response: 0.36, dampingFraction: 0.84)
    private let closeSpring = Animation.spring(response: 0.3, dampingFraction: 0.95)

    // MARK: Приветствие

    /// При запуске: чёлка раздвигается, буквы «Coddy» появляются по одной, глаза оглядываются и моргают.
    func greet() {
        greetTask?.cancel()
        greetTask = Task {
            guard await pause(350) else { return }
            withAnimation(openSpring) { mode = .greeting }
            guard await pause(300) else { return }
            // Курсор мигнул — и «Coddy» печатается по букве, как на машинке.
            guard await blinkCaret(times: 1) else { return }
            caretOn = true
            for i in 1...Self.wordmark.count {
                lettersShown = i
                guard await pause(Int.random(in: 85...150)) else { return }
            }
            guard await blinkCaret(times: 2) else { return }
            caretOn = false

            guard await pause(250) else { return }
            withAnimation(.easeInOut(duration: 0.3)) { look = -1 }
            guard await pause(500) else { return }
            withAnimation(.easeInOut(duration: 0.4)) { look = 1 }
            guard await pause(550) else { return }
            withAnimation(.easeInOut(duration: 0.3)) { look = 0 }
            guard await pause(280) else { return }
            await blinkOnce()

            guard await pause(700) else { return }
            withAnimation(closeSpring) {
                mode = .closed
                lettersShown = 0
            }
        }
    }

    // MARK: Карусель

    func setPage(_ newPage: Page) {
        guard newPage != page else { return }
        pageDirection = newPage.rawValue > page.rawValue ? 1 : -1
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { page = newPage }
    }

    /// Свайп: +1 — следующая страница, -1 — предыдущая (у краёв ничего не делает).
    /// Возвращает, перелистнули ли.
    @discardableResult
    func turnPage(_ delta: Int) -> Bool {
        guard mode == .open, let target = Page(rawValue: page.rawValue + delta) else { return false }
        setPage(target)
        return true
    }

    // MARK: Карман

    /// Над чёлкой появились файлы: сразу раскрыться на рабочем пространстве и подсветить карман.
    func fileDragEntered() {
        closeTask?.cancel()
        closeTask = nil
        if mode != .open { open() }
        setPage(.work)
        if !fileDragOver { fileDragOver = true }
    }

    func fileDragExited() {
        if fileDragOver { fileDragOver = false }
    }

    func dropFiles(_ urls: [URL]) {
        fileDragExited()
        pocket.add(urls)
    }

    /// Файл потащили из кармана наружу: свернуться, чтобы бросить можно было и под чёлку.
    func pocketDragStarted() {
        guard !pinnedOpen else { return }
        close()
    }

    // MARK: События

    /// Чёлка сама показывает событие на пару секунд.
    /// Если панель открыта — не перебиваем её: карточка и так обновится.
    /// Показывается событие другого источника — новое ждёт очереди; того же — сразу заменяет.
    func show(_ new: NotchEvent) {
        guard mode != .open else { return }
        if mode == .compact, compactTask != nil, let current = event, !current.sameSource(as: new) {
            if current != new, !pending.contains(new) {
                // Событие той же сессии заменяет её прежнее в очереди.
                pending.removeAll { $0.sameSource(as: new) }
                pending.append(new)
                // Очередь короткая: при пачке событий показываем последние, остальное видно в карточке.
                if pending.count > Self.maxPending { pending.removeFirst(pending.count - Self.maxPending) }
            }
            return
        }
        pending.removeAll { $0.sameSource(as: new) }
        greetTask?.cancel()
        compactTask?.cancel()
        caretOn = false
        compactTask = Task {
            var next: NotchEvent? = new
            while let item = next {
                if mode == .compact, event != nil {
                    // Новое событие поверх старого — мягко сменить содержимое, не закрывая чёлку.
                    if event != item {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { event = item }
                    }
                } else {
                    event = item
                    lettersShown = 0
                    withAnimation(openSpring) { mode = .compact }
                }
                guard await pause(item.duration) else { return }
                next = pending.isEmpty ? nil : pending.removeFirst()
            }
            withAnimation(closeSpring) { mode = .closed }
            compactTask = nil
            guard await pause(500) else { return }
            if mode != .compact { event = nil }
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
            if pinnedOpen { return }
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

    /// Открыть панель (наведение; также флаг запуска --open для проверки без мыши).
    func open() {
        greetTask?.cancel()
        compactTask?.cancel()
        compactTask = nil
        pending.removeAll()
        lettersShown = 0
        caretOn = false
        openTask = nil
        // Чёлка и её содержимое растут в одной анимации (см. AnyTransition.panelContent).
        withAnimation(openSpring) { mode = .open }
        startIdle()
    }

    private func close() {
        openTask?.cancel()
        openTask = nil
        idleTask?.cancel()
        idleTask = nil
        page = .work
        fileDragOver = false
        pocket.endHover()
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

    /// Курсор мигает: false — если задачу отменили.
    private func blinkCaret(times: Int) async -> Bool {
        for _ in 0..<times {
            caretOn = true
            guard await pause(260) else { return false }
            caretOn = false
            guard await pause(220) else { return false }
        }
        return true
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
