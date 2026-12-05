import SwiftUI

/// Форма чёлки: сверху «ушки» (вогнутые дуги, чтобы форма плавно вырастала из края экрана),
/// снизу скруглённые углы. Все скругления — точные дуги окружностей. Радиусы анимируются.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// true — только контур боков и низа, без линии по краю экрана (для каймы).
    var openTop = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let b = max(0, min(bottomRadius, rect.height - t, (rect.width - 2 * t) / 2))
        let left = rect.minX + t
        let right = rect.maxX - t

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Левое ушко: вогнутая дуга от края экрана вниз к боковой стенке.
        p.addArc(tangent1End: CGPoint(x: left, y: rect.minY),
                 tangent2End: CGPoint(x: left, y: rect.maxY), radius: t)
        // Левый нижний угол.
        p.addArc(tangent1End: CGPoint(x: left, y: rect.maxY),
                 tangent2End: CGPoint(x: right, y: rect.maxY), radius: b)
        // Правый нижний угол.
        p.addArc(tangent1End: CGPoint(x: right, y: rect.maxY),
                 tangent2End: CGPoint(x: right, y: rect.minY), radius: b)
        // Правое ушко.
        p.addArc(tangent1End: CGPoint(x: right, y: rect.minY),
                 tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: t)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        if !openTop { p.closeSubpath() }
        return p
    }
}
