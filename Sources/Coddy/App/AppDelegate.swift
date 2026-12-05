import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?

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
        panel = NotchPanel(debug: debug)
        panel?.place()
        panel?.model.greet()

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
