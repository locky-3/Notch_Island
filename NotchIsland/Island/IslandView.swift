import SwiftUI

/// Wyspa narysowana w górnej części panelu, wyśrodkowana nad notchem.
struct IslandView: View {
    let model: IslandViewModel

    var body: some View {
        let height = model.bodySize.height
        ZStack(alignment: .top) {
            IslandShape(topCornerRadius: model.topCornerRadius, bottomCornerRadius: model.bottomCornerRadius)
                .fill(.black)

            content
                .padding(.horizontal, model.topCornerRadius)
        }
        .frame(width: model.shapeSize.width, height: height)
        .clipShape(IslandShape(topCornerRadius: model.topCornerRadius, bottomCornerRadius: model.bottomCornerRadius))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .collapsed, .compact:
            EmptyView()
        case .expanded:
            VStack(spacing: 0) {
                Color.clear.frame(height: model.notchSize.height)
                Text("NotchIsland")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .transition(.opacity)
        }
    }
}
