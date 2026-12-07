import CoreGraphics

/// Размеры чёлки в каждом состоянии.
enum NotchLayout {
    /// Радиус «ушек» у края экрана, когда чёлка шире выреза.
    static let ear: CGFloat = 8
    /// Радиус нижних углов в закрытом и компактном виде (как у выреза).
    static let bottomRadiusSmall: CGFloat = 10
    /// Радиус нижних углов раскрытой панели.
    static let bottomRadiusOpen: CGFloat = 24
    /// Ширина «безопасной зоны» слева и справа от выреза в приветствии и компактном виде.
    /// Всё содержимое стоит внутри этих зон и никогда не заходит под физический вырез.
    static let sideWidth: CGFloat = 90
    /// Боковые зоны для событий Claude шире: слева значок приложения и имя проекта.
    static let sideWidthWide: CGFloat = 120
    /// Раскрытая панель (без ушек).
    static let openSize = CGSize(width: 520, height: 206)
    /// Отступ шапки раскрытой панели от левого и правого края.
    static let headerInset: CGFloat = 22
    /// Запас в окне под тень раскрытой панели.
    static let shadowMargin: CGFloat = 30

    /// Размер чёрного тела (без ушек).
    static func bodySize(_ mode: NotchViewModel.Mode, notch: CGSize, side: CGFloat = sideWidth) -> CGSize {
        switch mode {
        case .closed: notch
        case .greeting, .compact: CGSize(width: notch.width + 2 * side, height: notch.height)
        case .open: CGSize(width: max(openSize.width, notch.width + 240), height: openSize.height)
        }
    }

    static func earRadius(_ mode: NotchViewModel.Mode) -> CGFloat {
        mode == .closed ? 0 : ear
    }

    static func bottomRadius(_ mode: NotchViewModel.Mode) -> CGFloat {
        mode == .open ? bottomRadiusOpen : bottomRadiusSmall
    }

    /// Размер окна: помещается самое большое состояние вместе с тенью.
    static func windowSize(notch: CGSize) -> CGSize {
        let open = bodySize(.open, notch: notch)
        return CGSize(width: open.width + 2 * ear + 2 * shadowMargin, height: open.height + shadowMargin)
    }
}
