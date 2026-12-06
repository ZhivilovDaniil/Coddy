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

    /// Работа без событий дольше этого — считаем, что её прервали (Esc не вызывает хук Stop).
    static let staleWork: TimeInterval = 20 * 60
    /// Готовые и открытые сессии без событий дольше этого из карточки убираем.
    static let forgetAfter: TimeInterval = 12 * 60 * 60

    private(set) var sessions: [String: ClaudeSession] = [:]
    /// Хуки Coddy прописаны в настройках Claude Code.
    private(set) var hooksInstalled = false

    /// Событие, которое чёлка показывает сама (вызывается уже после решения «показывать ли»).
    @ObservationIgnored var onAlert: ((ClaudeNotice) -> Void)?

    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Время последнего события по сессиям. Не наблюдается: обновляется на каждом действии Claude,
    /// а перерисовка нужна только когда меняется видимое.
    @ObservationIgnored private var lastEvent: [String: Date] = [:]

    func start() {
        refreshHooksInstalled()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = Event(note.userInfo) else { return }
            MainActor.assumeIsolated { self?.handle(event) }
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
    static func play(_ alert: ClaudeAlert) {
        let (name, volume): (String, Float) = switch alert {
        case .done: ("Pop", 0.35)
        case .waiting: ("Glass", 0.6)
        case .failed: ("Basso", 0.45)
        }
        guard let sound = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        sound.volume = volume
        sound.play()
    }
}
