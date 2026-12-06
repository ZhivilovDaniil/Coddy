import AppKit

/// Приложения, в которых идут сессии Claude: значок и переход к сессии.
@MainActor
enum ClaudeApps {
    static let terminal = "com.apple.Terminal"
    static let iTerm = "com.googlecode.iterm2"

    private static var icons: [String: NSImage] = [:]

    /// Значок приложения (кэшируется).
    static func icon(_ bundle: String?) -> NSImage? {
        guard let bundle else { return nil }
        if let cached = icons[bundle] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundle] = image
        return image
    }

    static func focus(_ session: ClaudeSession) {
        guard let bundle = session.appBundle else { return activateApp(session) }
        // VS Code: только вывести приложение вперёд. Открывать папку проекта нельзя —
        // VS Code перезагружает окно (и обрывает сессию Claude в нём), проверено 2026-12-06.
        if let tty = session.tty, bundle == terminal || bundle == iTerm, focusTab(bundle: bundle, tty: tty) {
            return
        }
        activateApp(session)
    }

    private static func activateApp(_ session: ClaudeSession) {
        if let pid = session.appPID, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        } else if let id = session.appBundle,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Выбрать вкладку Терминала / iTerm с этим tty. Первый раз macOS спросит разрешение
    /// «Coddy хочет управлять Терминалом». Нет разрешения или вкладки — false.
    private static func focusTab(bundle: String, tty: String) -> Bool {
        let safeTTY = tty.filter { $0.isLetter || $0.isNumber || $0 == "/" }
        let source: String
        if bundle == terminal {
            source = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(safeTTY)" then
                            set selected of t to true
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end tell
            return false
            """
        } else {
            source = """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(safeTTY)" then
                                select w
                                select t
                                select s
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return false
            """
        }
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil && result?.booleanValue == true
    }
}
