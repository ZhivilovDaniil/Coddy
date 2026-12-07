import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?
    private let battery = BatteryMonitor()
    private let claude = ClaudeMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Coddy уже работает (например, запустили ещё раз из Spotlight) — второй копии не нужно.
        let me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me.processIdentifier }
        if !others.isEmpty {
            NSApp.terminate(nil)
            return
        }

        let debug = CommandLine.arguments.contains("--debug")
        let model = NotchViewModel(battery: battery, claude: claude)
        panel = NotchPanel(model: model, debug: debug)
        panel?.place()
        model.greet()

        battery.onEvent = { [weak model] event in model?.show(.battery(event)) }
        battery.start()
        claude.onAlert = { [weak model] alert in model?.show(.claude(alert)) }
        claude.onLimitAlert = { [weak model] alert in model?.show(.limit(alert)) }
        claude.start()
        model.music.onTrackChange = { [weak model] track in model?.show(.music(track)) }
        model.music.start()

        // --battery-demo: после приветствия по очереди показать все события батареи (для проверки без кабеля).
        if CommandLine.arguments.contains("--battery-demo") {
            Task {
                for event in [BatteryEvent.pluggedIn, .full, .unplugged, .low(20)] {
                    try? await Task.sleep(for: .seconds(5))
                    model.show(.battery(event))
                }
            }
        }

        // --claude-demo: после приветствия показать события Claude (и одно совпадение с батареей — очередь).
        if CommandLine.arguments.contains("--claude-demo") {
            Task {
                try? await Task.sleep(for: .seconds(5))
                let demo: [(ClaudeAlert, String, String)] = [
                    (.done, "coddy", "com.microsoft.VSCode"),
                    (.waiting, "fixy-crm", "com.apple.Terminal"),
                    (.failed, "очень-длинное-имя-проекта", "com.anthropic.claudefordesktop"),
                ]
                for (i, (alert, project, bundle)) in demo.enumerated() {
                    ClaudeSound.play(alert)
                    model.show(.claude(ClaudeNotice(alert: alert, session: "demo\(i)", project: project, appBundle: bundle)))
                    try? await Task.sleep(for: .seconds(6))
                }
                model.show(.claude(ClaudeNotice(alert: .done, session: "demo0", project: "coddy", appBundle: "com.microsoft.VSCode")))
                try? await Task.sleep(for: .milliseconds(500))
                model.show(.battery(.pluggedIn))
            }
        }

        // --open: открыть панель сразу после приветствия (для скриншотов без мыши).
        if CommandLine.arguments.contains("--open") {
            Task {
                try? await Task.sleep(for: .seconds(4))
                model.pinnedOpen = true
                model.open()
                // --system: сразу показать мониторинг системы.
                if CommandLine.arguments.contains("--system") { model.setPage(.system) }
                if CommandLine.arguments.contains("--music") { model.setPage(.music) }
            }
        }

        // Подключили монитор, сменили разрешение — пересчитываем положение чёлки.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.panel?.place() }
        }
    }
}
