import AppKit

// Агент без иконки в Dock: всё живёт в чёлке.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
