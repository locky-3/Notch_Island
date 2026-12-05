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
            if let activity = model.currentActivity, let module = model.currentModule, !model.hasNotch {
                // Bez notcha: obie części obok siebie (np. ikona głośności tuż przy pasku),
                // pigułka w rozmiarze treści.
                HStack(spacing: IslandMetrics.pillContentSpacing) {
                    module.anyCompactLeading(for: activity).fixedSize()
                    module.anyCompactTrailing(for: activity).fixedSize()
                }
                .frame(height: model.notchSize.height)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    model.setPillContentWidth(width, for: activity.id)
                }
                .foregroundStyle(.white)
                .id(activity.id)
                .transition(.islandContent)
            } else if let activity = model.currentActivity, let module = model.currentModule {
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
        let size = model.bodySize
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
        // Treść od razu w docelowym rozmiarze, przypięta do środka górnej krawędzi; rosnący
        // kształt ją odsłania. Bez tego układ przeliczał się w każdej klatce i tekst „pływał”.
        .frame(width: size.width, height: size.height, alignment: .top)
        .animation(nil, value: size)
    }
}

extension AnyTransition {
    /// Treść wyspy tylko się przenika: ruch (zmianę rozmiaru) robi sam kształt, więc całość
    /// wygląda jak jeden ruch. Krótkie przejście sprawia, że treść jest widoczna, zanim kształt
    /// skończy się rozszerzać, i znika, zanim zacznie się zwężać. Przerwane w połowie (kursor
    /// zjechał) odwraca się od bieżącej przezroczystości.
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.18)),
            removal: .opacity.animation(.easeIn(duration: 0.1))
        )
    }
}
