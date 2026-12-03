import CoreGraphics
import Testing
@testable import NotchIsland

@MainActor
@Suite("IslandViewModel")
struct IslandViewModelTests {
    private static let notchedScreen = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
        auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
    )

    @Test func collapsedIslandCoversNotchExactly() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.notchedScreen)
        #expect(model.state == .collapsed)
        #expect(model.bodySize == CGSize(width: 185, height: 32))
        #expect(model.shapeSize.width == 185 + 2 * IslandMetrics.notchEarRadius)
    }

    @Test func hoverExpandsAfterDelayAndCollapsesImmediately() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 20))
        model.setHovering(true)
        #expect(model.state == .collapsed)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.state == .expanded)
        model.setHovering(false)
        #expect(model.state == .collapsed)
    }

    @Test func shortHoverDoesNotExpand() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 100))
        model.setHovering(true)
        try await Task.sleep(for: .milliseconds(20))
        model.setHovering(false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.state == .collapsed)
    }

    @Test func pillWithoutNotchHasNoEars() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        ))
        #expect(model.topCornerRadius == 0)
        #expect(model.bottomCornerRadius == 16)
        #expect(model.shapeSize == NotchGeometry.virtualPillSize)
    }
}
