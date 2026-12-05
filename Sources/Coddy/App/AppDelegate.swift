import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?
    private let battery = BatteryMonitor()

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
        let model = NotchViewModel(battery: battery)
        panel = NotchPanel(model: model, debug: debug)
        panel?.place()
        model.greet()

        battery.onEvent = { [weak model] event in model?.show(event) }
        battery.start()

        // --battery-demo: после приветствия по очереди показать все события батареи (для проверки без кабеля).
        if CommandLine.arguments.contains("--battery-demo") {
            Task {
                for event in [BatteryEvent.pluggedIn, .full, .unplugged, .low(20), .lowPower(true), .lowPower(false)] {
                    try? await Task.sleep(for: .seconds(5))
                    model.show(event)
                }
            }
        }

        // --open: открыть панель сразу после приветствия (для скриншотов без мыши).
        if CommandLine.arguments.contains("--open") {
            Task {
                try? await Task.sleep(for: .seconds(4))
                model.pinnedOpen = true
                model.open()
                // --system: сразу показать мониторинг системы.
                if CommandLine.arguments.contains("--system") { model.toggleSystem() }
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
