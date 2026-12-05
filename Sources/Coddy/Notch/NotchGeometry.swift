import AppKit

/// Где находится вырез и какого он размера.
struct NotchGeometry {
    /// Экран, на котором рисуем чёлку.
    let screen: NSScreen
    /// Прямоугольник выреза в координатах экрана (AppKit: y растёт вверх).
    let rect: CGRect
    /// Есть ли на экране настоящий вырез.
    let hasNotch: Bool

    @MainActor
    static func current() -> NotchGeometry? {
        // Встроенный экран с вырезом, иначе главный экран.
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let screen = notched ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        let frame = screen.frame

        if notched != nil,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            // Вырез — промежуток между левой и правой частью меню-бара.
            let height = screen.safeAreaInsets.top
            let x = frame.minX + left.width
            let width = frame.width - left.width - right.width
            let rect = CGRect(x: x, y: frame.maxY - height, width: width, height: height)
            return NotchGeometry(screen: screen, rect: rect, hasNotch: true)
        }

        // Экран без выреза: «псевдо-чёлка» сверху по центру высотой с меню-бар.
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, 24)
        let width: CGFloat = 200
        let rect = CGRect(x: frame.midX - width / 2, y: frame.maxY - menuBar, width: width, height: menuBar)
        return NotchGeometry(screen: screen, rect: rect, hasNotch: false)
    }
}
