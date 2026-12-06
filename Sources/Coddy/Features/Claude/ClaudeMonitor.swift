import AppKit
import Observation

/// Что чёлка сама показывает по сессии Claude.
enum ClaudeAlert: Hashable {
    case done
    case waiting   // нужно разрешение или ответ на вопрос
    case failed
}

/// Событие Claude для компактного вида: что случилось и в какой сессии.
struct ClaudeNotice: Hashable {
    let alert: ClaudeAlert
    let session: String
    let project: String
    let appBundle: String?
}

/// Лимиты подписки Claude: 5-часовое окно и неделя (из строки состояния Claude Code).
struct ClaudeLimits: Equatable {
    struct Window: Equatable {
        /// Использовано, 0–100 (целое — так и показываем).
        var used: Int
        var resetsAt: Date?

        /// Окно уже сбросилось — использовано 0.
        func current(now: Date) -> Int {
            if let resetsAt, now >= resetsAt { return 0 }
            return used
        }
    }

    var fiveHour: Window?
    var week: Window?
}

/// Предупреждение о лимите: окно перешло 80% или 95%.
struct ClaudeLimitAlert: Hashable {
    enum Kind: Hashable { case fiveHour, week }
    static let levels = [80, 95]

    let kind: Kind
    /// Порог, который перешли: 80 или 95.
    let level: Int
    /// Сколько использовано сейчас.
    let used: Int
    let resetsAt: Date?
}

/// Одна сессия Claude Code.
struct ClaudeSession: Identifiable, Equatable {
    enum State: Equatable {
        case ready       // открыта, ничего не делает
        case working
        case permission  // ждёт разрешения на действие
        case asking      // задал вопрос или ждёт одобрения плана
        case done
        case failed
    }

    let id: String
    var state: State
    /// Имя папки проекта (из папки, где сессия началась).
    var project: String
    /// Папка, где сессия началась (из неё — имя проекта).
    var root: String?
    /// Терминал сессии (/dev/ttys003): по нему Терминал выбирает нужную вкладку.
    var tty: String?
    var appPID: pid_t?
    var appBundle: String?
    /// Когда сменилось состояние (для «3 мин назад» и секундомера работы).
    var since: Date

    var isWaiting: Bool { state == .permission || state == .asking }
}

/// Следит за сессиями Claude Code по событиям из хуков (через `coddy-event`).
/// Никаких опросов: Coddy просыпается только когда приходит событие.
@MainActor
@Observable
final class ClaudeMonitor {
    /// Общее с `coddy-event` имя уведомления.
    nonisolated static let notificationName = Notification.Name("com.zhivilovdaniil.coddy.claude")
    nonisolated static let limitsNotificationName = Notification.Name("com.zhivilovdaniil.coddy.limits")

    /// Работа без событий дольше этого — считаем, что её прервали (Esc не вызывает хук Stop).
    static let staleWork: TimeInterval = 20 * 60
    /// Готовые и открытые сессии без событий дольше этого из карточки убираем.
    static let forgetAfter: TimeInterval = 12 * 60 * 60

    private(set) var sessions: [String: ClaudeSession] = [:]
    /// Хуки Coddy прописаны в настройках Claude Code.
    private(set) var hooksInstalled = false
    /// Лимиты подписки; nil — данных ещё не было.
    private(set) var limits: ClaudeLimits?
    /// Когда лимиты пришли последний раз. Не наблюдается: приходят с каждым ответом Claude,
    /// а перерисовка нужна только при смене цифр. Читается при открытии карточки.
    @ObservationIgnored private(set) var limitsUpdated: Date?

    /// Событие, которое чёлка показывает сама (вызывается уже после решения «показывать ли»).
    @ObservationIgnored var onAlert: ((ClaudeNotice) -> Void)?
    /// Предупреждение о лимите (уже после решения «показывать ли»).
    @ObservationIgnored var onLimitAlert: ((ClaudeLimitAlert) -> Void)?
    /// По какому окну до какого порога уже предупредили. Первое значение окна после запуска —
    /// точка отсчёта без предупреждения (иначе каждый перезапуск Coddy звенел бы заново).
    @ObservationIgnored private var limitAlerted: [ClaudeLimitAlert.Kind: (resetsAt: Date?, level: Int)] = [:]

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var limitsObserver: NSObjectProtocol?
    /// Время последнего события по сессиям. Не наблюдается: обновляется на каждом действии Claude,
    /// а перерисовка нужна только когда меняется видимое.
    @ObservationIgnored private var lastEvent: [String: Date] = [:]

    func start() {
        refreshHooksInstalled()
        loadSavedLimits()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = Event(note.userInfo) else { return }
            MainActor.assumeIsolated { self?.handle(event) }
        }
        limitsObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.limitsNotificationName, object: nil, queue: .main
        ) { [weak self] note in
            guard let update = LimitsUpdate(note.userInfo) else { return }
            MainActor.assumeIsolated { self?.handle(update) }
        }
    }

    /// Сессии для карточки: сначала ждущие, потом ошибки, работающие, готовые; внутри — свежие сверху.
    func visibleSessions(now: Date = .now) -> [ClaudeSession] {
        sessions.values
            .map { displayed($0, now: now) }
            .filter { now.timeIntervalSince(lastEvent[$0.id] ?? $0.since) < Self.forgetAfter || $0.state == .working || $0.isWaiting }
            .sorted { a, b in
                let pa = Self.priority(a.state), pb = Self.priority(b.state)
                return pa != pb ? pa < pb : a.since > b.since
            }
    }

    /// Панель открылась: перечитать настройки и забыть сессии, чьё приложение уже закрыто.
    func refresh() {
        refreshHooksInstalled()
        let dead = sessions.values.filter { s in
            guard let pid = s.appPID else { return false }
            return NSRunningApplication(processIdentifier: pid) == nil
        }
        for s in dead {
            sessions[s.id] = nil
            lastEvent[s.id] = nil
        }
    }

    /// Перейти прямо в сессию: окно VS Code с этим проектом, вкладку Терминала с этим tty;
    /// для остальных приложений — вывести приложение вперёд.
    func activate(_ session: ClaudeSession) {
        ClaudeApps.focus(session)
    }

    // MARK: События

    private struct Event: Sendable {
        let session: String
        let state: String
        let time: Date
        let cwd: String?
        let tty: String?
        let pid: pid_t?
        let bundle: String?

        init?(_ info: [AnyHashable: Any]?) {
            guard let info,
                  let session = info["session"] as? String,
                  let state = info["state"] as? String
            else { return nil }
            self.session = session
            self.state = state
            time = (info["time"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .now
            cwd = info["cwd"] as? String
            tty = info["tty"] as? String
            pid = (info["pid"] as? Int).map { pid_t($0) }
            bundle = info["bundle"] as? String
        }
    }

    private struct LimitsUpdate: Sendable {
        let five: ClaudeLimits.Window?
        let week: ClaudeLimits.Window?
        let time: Date

        init?(_ info: [AnyHashable: Any]?) {
            guard let info else { return nil }
            func window(_ key: String) -> ClaudeLimits.Window? {
                guard let used = info[key] as? Double else { return nil }
                let reset = (info[key + "Reset"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                return ClaudeLimits.Window(used: max(0, min(100, Int(used.rounded()))), resetsAt: reset)
            }
            five = window("five")
            week = window("week")
            guard five != nil || week != nil else { return nil }
            time = (info["time"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .now
        }
    }

    /// Склейка данных из разных сессий: у каждой свой снимок, и он может быть устаревшим.
    /// Внутри одного окна расход только растёт — берём больший; новее время сброса — значит, новое окно.
    private static func merge(_ old: ClaudeLimits.Window?, _ new: ClaudeLimits.Window?) -> ClaudeLimits.Window? {
        guard let new else { return old }
        guard let old else { return new }
        let o = old.resetsAt ?? .distantPast, n = new.resetsAt ?? .distantPast
        if n > o { return new }
        if n < o { return old }
        return ClaudeLimits.Window(used: max(old.used, new.used), resetsAt: old.resetsAt)
    }

    private func handle(_ update: LimitsUpdate) {
        limitsUpdated = max(update.time, limitsUpdated ?? .distantPast)
        let new = ClaudeLimits(fiveHour: Self.merge(limits?.fiveHour, update.five),
                               week: Self.merge(limits?.week, update.week))
        // Пишем, только если поменялись цифры или время сброса.
        if new != limits {
            limits = new
            saveLimits()
        }
        checkLimit(.fiveHour, new.fiveHour)
        checkLimit(.week, new.week)
    }

    // MARK: Последние лимиты между запусками

    private static let savedLimitsKey = "claudeLimits"

    /// После перезапуска Coddy показать последние известные цифры, не дожидаясь ответа Claude.
    /// Уже сброшенное окно покажется как 0% (см. `Window.current`).
    private func loadSavedLimits() {
        guard let d = UserDefaults.standard.dictionary(forKey: Self.savedLimitsKey) else { return }
        func window(_ key: String) -> ClaudeLimits.Window? {
            guard let used = d[key] as? Int else { return nil }
            let reset = (d[key + "Reset"] as? Double).map(Date.init(timeIntervalSince1970:))
            return ClaudeLimits.Window(used: used, resetsAt: reset)
        }
        let saved = ClaudeLimits(fiveHour: window("five"), week: window("week"))
        guard saved.fiveHour != nil || saved.week != nil else { return }
        limits = saved
        limitsUpdated = (d["updated"] as? Double).map(Date.init(timeIntervalSince1970:))
        // Сохранённые цифры — точка отсчёта для предупреждений: перезапуск не звенит заново.
        if let w = saved.fiveHour { limitAlerted[.fiveHour] = (w.resetsAt, ClaudeLimitAlert.levels.last { w.used >= $0 } ?? 0) }
        if let w = saved.week { limitAlerted[.week] = (w.resetsAt, ClaudeLimitAlert.levels.last { w.used >= $0 } ?? 0) }
    }

    private func saveLimits() {
        guard let limits else { return }
        var d: [String: Any] = [:]
        if let w = limits.fiveHour {
            d["five"] = w.used
            if let r = w.resetsAt { d["fiveReset"] = r.timeIntervalSince1970 }
        }
        if let w = limits.week {
            d["week"] = w.used
            if let r = w.resetsAt { d["weekReset"] = r.timeIntervalSince1970 }
        }
        if let u = limitsUpdated { d["updated"] = u.timeIntervalSince1970 }
        UserDefaults.standard.set(d, forKey: Self.savedLimitsKey)
    }

    /// Окно перешло порог — один раз на порог в каждом окне; сразу через два — только верхний.
    private func checkLimit(_ kind: ClaudeLimitAlert.Kind, _ window: ClaudeLimits.Window?) {
        guard let window else { return }
        let level = ClaudeLimitAlert.levels.last { window.used >= $0 } ?? 0
        guard let seen = limitAlerted[kind] else {
            limitAlerted[kind] = (window.resetsAt, level)  // точка отсчёта
            return
        }
        // Новое окно (сброс прошёл) — считаем заново.
        let already = seen.resetsAt == window.resetsAt ? seen.level : 0
        limitAlerted[kind] = (window.resetsAt, max(level, already))
        guard level > already else { return }
        let alert = ClaudeLimitAlert(kind: kind, level: level, used: window.used, resetsAt: window.resetsAt)
        ClaudeSound.play(limit: alert)
        onLimitAlert?(alert)
    }

    private func handle(_ event: Event) {
        // Событие пришло — значит, хуки точно стоят.
        if !hooksInstalled { hooksInstalled = true }

        // Хуки запускаются параллельно — опоздавшее событие не должно откатить состояние.
        if let last = lastEvent[event.session], event.time < last { return }
        lastEvent[event.session] = event.time

        if event.state == "ended" {
            if sessions[event.session] != nil { sessions[event.session] = nil }
            return
        }

        let existing = sessions[event.session]
        var session = existing ?? ClaudeSession(
            id: event.session, state: .ready, project: "Claude",
            root: nil, tty: nil, appPID: nil, appBundle: nil, since: event.time)
        // Проект — папка, где сессия началась (Claude может потом зайти в подпапку).
        if session.root == nil, let cwd = event.cwd, !cwd.isEmpty {
            session.root = cwd
            let name = (cwd as NSString).lastPathComponent
            session.project = name.isEmpty || name == "/" ? cwd : name
        }
        if let tty = event.tty { session.tty = tty }
        if let pid = event.pid { session.appPID = pid }
        if let bundle = event.bundle { session.appBundle = bundle }

        let old = session.state
        let new: ClaudeSession.State
        switch event.state {
        case "ready": new = old == .ready ? .ready : old
        case "working": new = .working
        case "permission": new = .permission
        case "asking": new = .asking
        case "done": new = .done
        case "failed": new = .failed
        case "idle":
            // «Ждёт ввода» через минуту после ответа — не новость. Но если висим в «работает»
            // (ответ прервали по Esc, Stop не пришёл), значит Claude уже свободен.
            new = old == .working ? .ready : old
        default: return
        }

        if new != old {
            session.state = new
            session.since = event.time
        }
        // Пишем, только если видимое изменилось (иначе каждое действие Claude перерисовывало бы карточку).
        if session != existing { sessions[event.session] = session }

        guard new != old else { return }
        let alert: ClaudeAlert? = switch new {
        case .done: .done
        case .permission, .asking: old == .permission || old == .asking ? nil : .waiting
        case .failed: .failed
        default: nil
        }
        guard let alert else { return }
        // Приложение с сессией и так впереди — показываем без звука (окон может быть несколько,
        // и сессия может быть не в том, на которое ты смотришь).
        let appInFront = session.appPID != nil
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == session.appPID
        if !appInFront { ClaudeSound.play(alert) }
        onAlert?(ClaudeNotice(alert: alert, session: session.id, project: session.project, appBundle: session.appBundle))
    }

    /// Как показывать сессию сейчас: «работает» без событий 20 мин — работу, скорее всего, прервали.
    private func displayed(_ s: ClaudeSession, now: Date) -> ClaudeSession {
        let last = lastEvent[s.id] ?? s.since
        guard s.state == .working, now.timeIntervalSince(last) > Self.staleWork else { return s }
        var copy = s
        copy.state = .ready
        copy.since = last
        return copy
    }

    private static func priority(_ state: ClaudeSession.State) -> Int {
        switch state {
        case .permission, .asking: 0
        case .failed: 1
        case .working: 2
        case .done: 3
        case .ready: 4
        }
    }

    // MARK: Хуки

    /// Путь к настройкам Claude Code пользователя.
    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
    }

    private func refreshHooksInstalled() {
        let text = (try? String(contentsOf: Self.settingsURL, encoding: .utf8)) ?? ""
        let installed = text.contains("coddy-event")
        if installed != hooksInstalled { hooksInstalled = installed }
    }
}

/// Звуки событий Claude: системные, негромкие.
enum ClaudeSound {
    @MainActor
    static func play(limit: ClaudeLimitAlert) {
        play(name: limit.level >= 95 ? "Glass" : "Pop", volume: limit.level >= 95 ? 0.6 : 0.4)
    }

    @MainActor
    private static func play(name: String, volume: Float) {
        guard let sound = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        sound.volume = volume
        sound.play()
    }

    @MainActor
    static func play(_ alert: ClaudeAlert) {
        let (name, volume): (String, Float) = switch alert {
        case .done: ("Pop", 0.35)
        case .waiting: ("Glass", 0.6)
        case .failed: ("Basso", 0.45)
        }
        play(name: name, volume: volume)
    }
}
