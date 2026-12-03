import SwiftUI

/// Wyspa narysowana w górnej części panelu, wyśrodkowana nad notchem.
struct IslandView: View {
    let model: IslandViewModel

    var body: some View {
        let height = model.bodySize.height
        ZStack(alignment: .top) {
            IslandShape(topCornerRadius: model.topCornerRadius, bottomCornerRadius: model.bottomCornerRadius)
                .fill(.black)

            if model.isDropTargeted {
                // Plik nad wyspą: obrys pokazuje, że można upuścić.
                IslandShape(topCornerRadius: model.topCornerRadius, bottomCornerRadius: model.bottomCornerRadius)
                    .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
            }

            content
                .padding(.horizontal, model.topCornerRadius)
        }
        .frame(width: model.shapeSize.width, height: height)
        .clipShape(IslandShape(topCornerRadius: model.topCornerRadius, bottomCornerRadius: model.bottomCornerRadius))
        // Wyspa jest zawsze czarna: widoki modułów (compact i expanded) rysujemy w ciemnym schemacie,
        // niezależnie od wyglądu systemu.
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .collapsed:
            EmptyView()
        case .compact:
            if let activity = model.currentActivity, let module = model.currentModule {
                let side = model.compactSideWidth
                HStack(spacing: 0) {
                    module.anyCompactLeading(for: activity)
                        .frame(width: side, alignment: .leading)
                    Color.clear
                        .frame(width: model.notchSize.width)
                    module.anyCompactTrailing(for: activity)
                        .frame(width: side, alignment: .trailing)
                }
                .frame(height: model.notchSize.height)
                .foregroundStyle(.white)
                .id(activity.id)
                .transition(.islandContent)
            }
        case .expanded:
            ExpandedIslandContent(model: model)
                .transition(.islandContent)
        }
    }
}

/// Rozwinięta wyspa: widok modułu, który jest teraz używany (bez zakładek).
private struct ExpandedIslandContent: View {
    let model: IslandViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.frame(height: model.notchSize.height)
            if let module = model.selectedModule {
                module.anyExpandedView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .id(module.id)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, IslandMetrics.expandedPadding)
        .padding(.bottom, 14)
    }
}

extension AnyTransition {
    /// Treść wyspy pojawia się z rozmycia i lekkiego powiększenia, jak w Dynamic Island.
    /// Ma własną, krótką animację: treść jest widoczna, zanim kształt skończy się rozszerzać,
    /// i znika, zanim zacznie się zwężać (inaczej przez chwilę widać pustą czarną wyspę).
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: contentChange.animation(.easeOut(duration: 0.16)),
            removal: contentChange.animation(.easeIn(duration: 0.1))
        )
    }

    private static var contentChange: AnyTransition {
        .modifier(
            active: IslandContentTransition(progress: 0),
            identity: IslandContentTransition(progress: 1)
        )
    }
}

private struct IslandContentTransition: ViewModifier {
    let progress: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .scaleEffect(0.94 + 0.06 * progress, anchor: .top)
    }
}
