import CoreGraphics
import Testing
@testable import NotchIsland

@MainActor
@Suite("Pigułka bez notcha")
struct IslandPillTests {
    private static let externalScreen = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        safeAreaTop: 0, auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil
    )

    private func model(with activity: Activity) -> (IslandViewModel, DemoModule) {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.externalScreen)
        let demo = DemoModule()
        model.setModules([demo])
        model.apply(.show(activity), from: demo.id)
        return (model, demo)
    }

    @Test func idlePillIsSmall() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.externalScreen)
        #expect(model.state == .collapsed)
        #expect(model.shapeSize.width <= 120)
    }

    @Test func compactPillFitsContentWithoutNotchGap() {
        let activity = Activity(moduleID: "demo", key: "alert", priority: .high, lifetime: .continuous)
        let (model, _) = model(with: activity)
        // Przed pomiarem: dwa pola obok siebie, bez 200-punktowej przerwy na notch.
        #expect(model.bodySize.width == max(NotchGeometry.virtualPillSize.width,
                                            2 * IslandMetrics.compactSideWidth + IslandMetrics.pillContentSpacing))

        model.setPillContentWidth(150.4, for: activity.id)
        #expect(model.bodySize.width == 151)
        // Krótka treść: pigułka nie mniejsza niż bezczynna.
        model.setPillContentWidth(60, for: activity.id)
        #expect(model.bodySize.width == NotchGeometry.virtualPillSize.width)
        // Pomiar innej aktywności nie zmienia bieżącej.
        model.setPillContentWidth(300, for: Activity.ID(moduleID: "demo", key: "other"))
        #expect(model.bodySize.width == NotchGeometry.virtualPillSize.width)
        model.stopModules()
    }

    @Test func notchedScreenIgnoresPillMeasurement() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        ))
        let demo = DemoModule()
        model.setModules([demo])
        let activity = Activity(moduleID: demo.id, key: "alert", priority: .high, lifetime: .continuous)
        model.apply(.show(activity), from: demo.id)
        model.setPillContentWidth(60, for: activity.id)
        #expect(model.bodySize.width == 185 + 2 * model.compactSideWidth)
        model.stopModules()
    }
}
