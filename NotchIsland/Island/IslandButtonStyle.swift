import SwiftUI

/// Przycisk na wyspie: duży obszar kliknięcia, podświetlenie pod kursorem i sprężyste
/// wciśnięcie. Akcja działa od razu przy puszczeniu (panel przyjmuje pierwsze kliknięcie).
struct IslandButtonStyle: ButtonStyle {
    /// Średnica tła podświetlenia; obszar kliknięcia jest taki sam.
    var size: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        IslandButton(configuration: configuration, size: size)
    }
}

private struct IslandButton: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                Circle().fill(.white.opacity(configuration.isPressed ? 0.22 : isHovered ? 0.12 : 0))
            )
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(isEnabled ? 1 : 0.35)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == IslandButtonStyle {
    static var island: IslandButtonStyle { IslandButtonStyle() }
    static func island(size: CGFloat) -> IslandButtonStyle { IslandButtonStyle(size: size) }
}
