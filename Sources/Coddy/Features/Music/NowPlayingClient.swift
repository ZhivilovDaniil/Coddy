import AppKit
import Observation

/// Трек Яндекс Музыки из системного «Сейчас играет».
struct MusicTrack: Hashable {
    var title: String
    var artist: String
    var album: String
    var duration: Double?
    /// Позиция на момент снимка и скорость (0 — пауза): текущую позицию считаем сами, без опроса.
    var elapsed: Double?
    var rate: Double
    var snapshot: Date
    var artworkPath: String?

    /// Позиция сейчас, секунды.
    func position(at now: Date) -> Double? {
        guard let elapsed else { return nil }
        let value = elapsed + max(0, now.timeIntervalSince(snapshot)) * rate
        return duration.map { min(value, $0) } ?? value
    }
}

/// Яндекс Музыка через модуль `CoddyNowPlaying.dylib` внутри системного `perl` (R-007).
/// Модуль сам сообщает об изменениях (без опроса); команды — строками в его stdin.
/// Показываем и управляем только Яндекс Музыкой, другие плееры игнорируем.
@MainActor
@Observable
final class NowPlayingClient {
    static let yandexBundleID = "ru.yandex.desktop.music"

    enum State: Equatable {
        /// Модуль не завёлся (например, Apple закрыла доступ в новой macOS).
        case unavailable
        /// Яндекс Музыка не запущена.
        case notRunning
        /// Запускаем Яндекс Музыку, чтобы включить «Мою волну».
        case launching
        /// Не завелась за отведённое время.
        case launchFailed
        /// Запущена, но ничего не играла (или в «Сейчас играет» другой плеер).
        case idle
        case track(MusicTrack, playing: Bool)
    }

    private(set) var state: State = .notRunning
    /// Обложка текущего трека (загружается, только когда сменился файл).
    private(set) var artwork: NSImage?

    /// Трек сменился и играет — чёлка показывает его на пару секунд.
    var onTrackChange: ((MusicTrack) -> Void)?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var restarts = 0
    @ObservationIgnored private var lastSnapshot: [String: Any] = [:]
    @ObservationIgnored private var yandexRunning = false
    @ObservationIgnored private var launchDeadline: Task<Void, Never>?
    @ObservationIgnored private var lastTitleKey: String?
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        yandexRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.yandexBundleID).isEmpty
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if id == Self.yandexBundleID { self?.yandexLaunched() } }
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if id == Self.yandexBundleID { self?.yandexTerminated() } }
        }
        launchAdapter()
        recompute()
    }

    // MARK: Команды

    func togglePlayPause() {
        switch state {
        case .track: send("toggle")
        case .idle: send("play")
        case .notRunning, .launchFailed: playMyWave()
        case .launching, .unavailable: break
        }
    }

    func next() { send("next") }

    /// Показать окно Яндекс Музыки (запущена — вперёд, нет — запустить).
    func showPlayer() {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.yandexBundleID).first {
            app.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.yandexBundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
    func previous() { send("previous") }

    /// Перемотка на позицию (секунды). Полоска сдвигается сразу: плеер сообщает новую позицию
    /// с задержкой (на паузе — до ~2,5 с), а старые снимки до этого её не откатывают.
    func seek(to seconds: Double) {
        guard case .track(let track, _) = state else { return }
        let target = max(0, min(seconds, (track.duration ?? seconds) - 0.5))
        send(String(format: "seek %.2f", target))
        pendingSeek = (target, Date())
        lastSnapshot["elapsed"] = target
        lastSnapshot["timestamp"] = Date().timeIntervalSince1970
        recompute()
        seekRefresh?.cancel()
        seekRefresh = Task { [weak self] in
            for delay in [1.0, 2.0] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    @ObservationIgnored private var pendingSeek: (target: Double, at: Date)?
    @ObservationIgnored private var seekRefresh: Task<Void, Never>?

    /// Снимок пришёл сразу после перемотки, а позиция в нём ещё старая — подставляем ту, куда перемотали.
    private func applyPendingSeek() {
        guard let seek = pendingSeek else { return }
        let now = Date()
        guard now.timeIntervalSince(seek.at) < 3.5 else { pendingSeek = nil; return }
        let playing = lastSnapshot["playing"] as? Bool ?? false
        let expected = seek.target + (playing ? now.timeIntervalSince(seek.at) : 0)
        let reported: Double? = (lastSnapshot["elapsed"] as? Double).map { elapsed in
            let stamp = (lastSnapshot["timestamp"] as? Double) ?? now.timeIntervalSince1970
            return elapsed + (playing ? max(0, now.timeIntervalSince1970 - stamp) : 0)
        }
        if let reported, abs(reported - expected) < 1.5 {
            pendingSeek = nil  // плеер уже сообщил новую позицию
        } else {
            lastSnapshot["elapsed"] = seek.target
            lastSnapshot["timestamp"] = seek.at.timeIntervalSince1970
        }
    }

    // MARK: Полоска прогресса под курсором

    /// Полоска в координатах окна (начало сверху слева); нет на экране — nil.
    @ObservationIgnored var progressFrame: CGRect?
    /// Курсор над полоской — она толще.
    private(set) var progressHovered = false
    /// Тянут ползунок: доля трека под пальцем (перемотка — когда отпустят).
    private(set) var scrubFraction: Double?

    /// Курсор сдвинулся (точка в окне; nil — ушёл из панели). Своё слежение, как у кармана.
    func pointerMoved(to point: CGPoint?) {
        let inside = point.map { p in progressFrame.map { $0.insetBy(dx: -2, dy: -8).contains(p) } ?? false } ?? false
        if progressHovered != inside { progressHovered = inside }
    }

    func scrub(_ fraction: Double?) {
        if scrubFraction != fraction { scrubFraction = fraction }
    }

    /// Яндекс Музыка не запущена: запускаем без вывода окна вперёд и, как только она готова, — «Играть»
    /// (на старте у неё «Моя волна»).
    func playMyWave() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.yandexBundleID) else {
            setState(.launchFailed)
            return
        }
        setState(.launching)
        refreshSoon()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if error != nil { Task { @MainActor in self.setState(.launchFailed) } }
        }
        launchDeadline?.cancel()
        launchDeadline = Task { [weak self] in
            // Ждём, пока Яндекс Музыка появится в «Сейчас играет»; не появилась — пробуем «Играть» всё равно.
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, self.state == .launching else { return }
                if self.yandexIsSource { break }
            }
            guard let self, !Task.isCancelled, self.state == .launching else { return }
            self.send("play")
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, self.state == .launching else { return }
            self.setState(.launchFailed)
        }
    }

    private func send(_ command: String) {
        guard let input else { return }
        try? input.write(contentsOf: Data((command + "\n").utf8))
    }

    // MARK: Модуль

    private func launchAdapter() {
        guard let dylib = Bundle.main.url(forResource: "CoddyNowPlaying", withExtension: "dylib") else {
            setState(.unavailable)
            return
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Coddy/NowPlaying", isDirectory: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", "require DynaLoader; DynaLoader::dl_load_file($ARGV[0]) or die DynaLoader::dl_error(); sleep;",
                       dylib.path, caches.path]
        let out = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in self?.received(data) }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.adapterExited() }
        }
        do {
            try p.run()
            process = p
            input = inp.fileHandleForWriting
        } catch {
            setState(.unavailable)
        }
    }

    /// Модуль упал — перезапускаем пару раз с паузой, потом сдаёмся («недоступно»).
    private func adapterExited() {
        process = nil
        input = nil
        guard restarts < 3 else {
            setState(.unavailable)
            return
        }
        restarts += 1
        Task {
            try? await Task.sleep(for: .seconds(2 * restarts))
            launchAdapter()
        }
    }

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if json["error"] != nil {
                restarts = 3
                setState(.unavailable)
                continue
            }
            // Неполный снимок (описание трека не пришло) — описание того же плеера оставляем прежним
            // и переспрашиваем: опоздавшее описание модуль дошлёт.
            if json["partial"] as? Bool == true {
                if (json["pid"] as? Int) == (lastSnapshot["pid"] as? Int) {
                    lastSnapshot["playing"] = json["playing"]
                    if json["playing"] as? Bool != true { lastSnapshot["rate"] = 0 }
                } else {
                    lastSnapshot = json
                    refreshSoon()
                }
            } else {
                lastSnapshot = json
            }
            applyPendingSeek()
            restarts = 0
            recompute()
        }
    }

    // MARK: Состояние

    private var yandexIsSource: Bool {
        guard let pid = lastSnapshot["pid"] as? Int, pid > 0 else { return false }
        return NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier == Self.yandexBundleID
    }

    private func yandexLaunched() {
        yandexRunning = true
        recompute()
        // Плеер только запустился: первые события приходят, пока трека ещё нет. Переспросим.
        refreshSoon()
    }

    /// Переспросить модуль (одна команда; страница музыки открылась, плеер запустился).
    func refresh() {
        send("refresh")
    }

    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    private func refreshSoon() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            for delay in [1, 2, 3] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled else { return }
                if case .track = self.state { return }
                self.refresh()
            }
        }
    }

    private func yandexTerminated() {
        yandexRunning = false
        lastSnapshot = [:]
        lastTitleKey = nil
        recompute()
    }

    private func recompute() {
        if state == .unavailable { return }
        if yandexIsSource, let title = lastSnapshot["title"] as? String {
            let playing = lastSnapshot["playing"] as? Bool ?? false
            let track = MusicTrack(
                title: title,
                artist: lastSnapshot["artist"] as? String ?? "",
                album: lastSnapshot["album"] as? String ?? "",
                duration: lastSnapshot["duration"] as? Double,
                elapsed: lastSnapshot["elapsed"] as? Double,
                rate: playing ? (lastSnapshot["rate"] as? Double ?? 1) : 0,
                snapshot: (lastSnapshot["timestamp"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date(),
                artworkPath: lastSnapshot["artwork"] as? String
            )
            launchDeadline?.cancel()
            setState(.track(track, playing: playing))
            loadArtwork(track.artworkPath)
            // Новый трек заиграл — всплывашка (первый снимок после запуска Coddy — не новость).
            let key = "\(track.title)|\(track.artist)"
            if playing, key != lastTitleKey {
                if lastTitleKey != nil { onTrackChange?(track) }
                lastTitleKey = key
            } else if lastTitleKey == nil {
                lastTitleKey = key
            }
            return
        }
        if state == .launching { return }
        setState(yandexRunning ? .idle : (state == .launchFailed ? .launchFailed : .notRunning))
        if !yandexRunning { loadArtwork(nil) }
    }

    private func setState(_ new: State) {
        if state != new { state = new }
    }

    @ObservationIgnored private var artworkPathLoaded: String?

    private func loadArtwork(_ path: String?) {
        guard path != artworkPathLoaded else { return }
        artworkPathLoaded = path
        artwork = path.flatMap { NSImage(contentsOfFile: $0) }
    }
}
