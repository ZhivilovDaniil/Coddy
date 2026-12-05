// Рисует иконку Coddy: рыжий фон, чёрная чёлка, два рыжих глаза.
// Запуск: ./scripts/make-icon.sh (создаёт Resources/AppIcon.icns)
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let orangeTop = NSColor(srgbRed: 1.00, green: 0.62, blue: 0.24, alpha: 1)   // #FF9E3D
let orangeBottom = NSColor(srgbRed: 1.00, green: 0.40, blue: 0.05, alpha: 1) // #FF660D
let eye = NSColor(srgbRed: 1.00, green: 0.48, blue: 0.10, alpha: 1)         // #FF7A1A — фирменный рыжий

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024  // всё рисуем в сетке 1024

    // Фон — «сквиркл» по сетке иконок macOS (поле 100 px, радиус ~185).
    let bg = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                          xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: orangeTop, ending: orangeBottom)!.draw(in: bg, angle: -90)

    bg.addClip()

    // Чёлка — свисает с верхнего края, нижние углы скруглены.
    let notchW: CGFloat = 500 * s, notchH: CGFloat = 250 * s, r: CGFloat = 95 * s
    let notchTop: CGFloat = 924 * s
    let notch = NSBezierPath(roundedRect: NSRect(x: 512 * s - notchW / 2, y: notchTop - notchH,
                                                 width: notchW, height: notchH + r),
                             xRadius: r, yRadius: r)
    NSColor.black.setFill()
    notch.fill()

    // Глаза — две рыжие капсулы.
    let eyeW: CGFloat = 62 * s, eyeH: CGFloat = 112 * s, gap: CGFloat = 76 * s
    let eyeY = notchTop - notchH / 2 - eyeH / 2 - 8 * s
    for x in [512 * s - gap - eyeW / 2 + eyeW / 2 - eyeW, 512 * s + gap] {
        let e = NSBezierPath(roundedRect: NSRect(x: x, y: eyeY, width: eyeW, height: eyeH),
                             xRadius: eyeW / 2, yRadius: eyeW / 2)
        eye.setFill()
        e.fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(String, CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    let data = drawIcon(size: px).representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}
print("Иконки: \(outDir)")
