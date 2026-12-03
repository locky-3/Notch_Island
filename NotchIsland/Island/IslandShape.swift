import SwiftUI

/// Kształt wyspy: górne rogi wklęsłe („uszy” przechodzące w krawędź ekranu),
/// dolne zaokrąglone. Ciało wyspy jest węższe od ramki o `topCornerRadius` z każdej strony.
struct IslandShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    /// Rogi ciągłe (jak w sprzęcie Apple): krzywa zaczyna się dalej od narożnika
    /// i łagodniej w niego wchodzi niż zwykły łuk.
    private static let smoothing: CGFloat = 1.28

    func path(in rect: CGRect) -> Path {
        let k = Self.smoothing
        let top = max(0, min(topCornerRadius, rect.width / 4, rect.height / 2))
        let bottom = max(0, min(bottomCornerRadius, (rect.width - 2 * top) / (2 * k), (rect.height - top) / k))
        let reach = bottom * k

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Lewe ucho: wklęsła, łagodna krzywa od krawędzi ekranu do boku wyspy.
        path.addCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top * 1.4),
            control1: CGPoint(x: rect.minX + top * 0.62, y: rect.minY),
            control2: CGPoint(x: rect.minX + top, y: rect.minY + top * 0.45)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - reach))
        path.addCurve(
            to: CGPoint(x: rect.minX + top + reach, y: rect.maxY),
            control1: CGPoint(x: rect.minX + top, y: rect.maxY - reach * 0.18),
            control2: CGPoint(x: rect.minX + top + reach * 0.18, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - reach, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - reach),
            control1: CGPoint(x: rect.maxX - top - reach * 0.18, y: rect.maxY),
            control2: CGPoint(x: rect.maxX - top, y: rect.maxY - reach * 0.18)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top * 1.4))
        // Prawe ucho.
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - top, y: rect.minY + top * 0.45),
            control2: CGPoint(x: rect.maxX - top * 0.62, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

#Preview {
    IslandShape(topCornerRadius: 6, bottomCornerRadius: 12)
        .fill(.black)
        .frame(width: 200, height: 32)
        .padding()
        .background(.white)
}
