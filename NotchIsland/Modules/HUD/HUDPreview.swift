import SwiftUI

@MainActor
private struct HUDPreview: View {
    @State private var service = MockMediaKeyService()
    @State private var module: HUDModule?
    private let activity = Activity(
        moduleID: "hud", key: "level", priority: .highest, lifetime: .timed(.milliseconds(1500))
    )

    var body: some View {
        HStack(spacing: 24) {
            if let module {
                module.compactLeading(for: activity)
                module.compactTrailing(for: activity)
            }
        }
        .frame(width: 140, height: 32)
        .background(.black, in: .capsule)
        .preferredColorScheme(.dark)
        .task {
            let module = HUDModule(service: service)
            self.module = module
            module.start()
            service.send(.volume(level: 0.65, isMuted: false))
        }
        .onDisappear {
            module?.stop()
            module = nil
        }
    }
}

#Preview("HUD głośności") {
    HUDPreview().padding()
}
