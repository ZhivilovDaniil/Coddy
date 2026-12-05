import AppKit

/// Включение/выключение энергорежима.
///
/// У Apple нет открытого способа включить энергорежим без пароля администратора,
/// поэтому Coddy запускает быструю команду «Coddy Энергорежим» (действие «Режим энергосбережения → переключить»).
/// Если команды ещё нет — предлагает добавить её (файл лежит внутри Coddy.app),
/// а если файла нет — открывает настройки батареи. Ничего не работает в фоне: только по нажатию.
@MainActor
enum PowerMode {
    static let shortcutName = "Coddy Энергорежим"

    static func toggle() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", shortcutName]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finished in
            let ok = finished.terminationStatus == 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated { if !ok { offerSetup() } }
            }
        }
        do {
            try process.run()
        } catch {
            offerSetup()
        }
    }

    /// Команды нет — открыть её файл (macOS спросит «Добавить быструю команду?»),
    /// иначе — настройки батареи, где энергорежим включается вручную.
    private static func offerSetup() {
        if let url = Bundle.main.url(forResource: shortcutName, withExtension: "shortcut") {
            NSWorkspace.shared.open(url)
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
