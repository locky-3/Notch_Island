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
                HStack(spacing: 0) {
                    module.anyCompactLeading(for: activity)
                        .frame(width: IslandMetrics.compactSideWidth)
                    Color.clear
                        .frame(width: model.notchSize.width)
                    module.anyCompactTrailing(for: activity)
                        .frame(width: IslandMetrics.compactSideWidth)
                }
                .frame(height: model.notchSize.height)
                .id(activity.id)
                .transition(.opacity)
            }
        case .expanded:
            ExpandedIslandContent(model: model)
                .transition(.opacity)
        }
    }
}

/// Zawartość rozwiniętej wyspy: zakładki modułów (gdy jest ich kilka) i widok wybranego modułu.
private struct ExpandedIslandContent: View {
    let model: IslandViewModel

    var body: some View {
        let modules = model.enabledModules

        VStack(alignment: .leading, spacing: 8) {
            Color.clear.frame(height: model.notchSize.height)

            if modules.count > 1 {
                HStack(spacing: 6) {
                    ForEach(modules, id: \.id) { module in
                        let isSelected = module.id == model.selectedModule?.id
                        Button {
                            model.selectedModuleID = module.id
                        } label: {
                            Image(systemName: module.systemImage)
                                .frame(width: 28, height: 22)
                                .background(.white.opacity(isSelected ? 0.2 : 0), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .help(module.name)
                    }
                }
                .foregroundStyle(.white)
            }

            Group {
                if let module = model.selectedModule {
                    module.anyExpandedView()
                } else {
                    Text("Brak włączonych modułów")
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, IslandMetrics.expandedPadding)
        .padding(.bottom, 14)
    }
}
