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

    @Test func collapsedIslandHidesBehindNotch() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.notchedScreen)
        #expect(model.state == .collapsed)
        let inset = IslandMetrics.collapsedInset
        #expect(model.bodySize == CGSize(width: 185 - 2 * inset, height: 32 - inset))
        #expect(model.topCornerRadius == 0)   // bez uszu obok sprzętowego notcha
        #expect(model.shapeSize.width <= 185)
    }

    private static func activity(_ key: String = "alert", lifetime: ActivityLifetime = .continuous) -> Activity {
        Activity(moduleID: DemoModule().id, key: key, priority: .medium, lifetime: lifetime)
    }

    @Test func hoverExpandsAfterDelayAndCollapsesImmediately() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 20))
        model.setModules([DemoModule()])
        model.apply(.show(Self.activity()), from: DemoModule().id)
        model.setHovering(true)
        #expect(model.state == .compact)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.state == .expanded)
        #expect(model.selectedModuleID == DemoModule().id)
        model.setHovering(false)
        #expect(model.state == .compact)
        model.stopModules()
    }

    @Test func hoverWithNothingInUseDoesNotExpand() async throws {
        // Bateria bez alertu nie ma aktywności, więc nic nie jest używane.
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 20))
        model.setModules([BatteryModule(service: MockPowerService())])
        model.setHovering(true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.state == .collapsed)
        #expect(model.selectedModule == nil)
        model.stopModules()
    }

    @Test func hoverAfterActivityEndsShowsLastUsedModule() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 20))
        model.setModules([DemoModule()])
        model.apply(.show(Self.activity()), from: DemoModule().id)
        model.apply(.end(key: "alert"), from: DemoModule().id)
        #expect(model.state == .collapsed)
        model.setHovering(true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.state == .expanded)
        #expect(model.selectedModuleID == DemoModule().id)
        model.stopModules()
    }

    @Test func shortEventDoesNotComeBackOnHover() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 20))
        let events = SystemEventsModule(service: MockSystemEventsService(), settings: .ephemeral())
        model.setModules([events])
        let copied = Activity(moduleID: events.id, key: SystemEventsModule.eventKey, priority: .medium, lifetime: .timed(.seconds(2)))
        model.apply(.show(copied), from: events.id)
        model.apply(.end(key: SystemEventsModule.eventKey), from: events.id)
        model.setHovering(true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.state == .collapsed)
        model.stopModules()
    }

    @Test(.timeLimit(.minutes(1)))
    func expandedIslandFitsModuleContent() async throws {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 0))
        model.updateGeometry(Self.notchedScreen)
        let events = SystemEventsModule(service: MockSystemEventsService(), settings: .ephemeral())
        model.setModules([events])
        let copied = Activity(moduleID: events.id, key: SystemEventsModule.eventKey, priority: .medium, lifetime: .timed(.seconds(5)))
        model.apply(.show(copied), from: events.id)
        model.setHovering(true)
        #expect(await eventually { model.state == .expanded })
        #expect(model.bodySize == CGSize(width: events.expandedSize.width, height: 32 + events.expandedSize.height))
        #expect(model.bodySize.height < 32 + IslandMetrics.expandedContentHeight)
        model.stopModules()
    }

    @Test func compactWidthComesFromModule() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.notchedScreen)
        let battery = BatteryModule(service: MockPowerService())
        model.setModules([battery])
        let charging = Activity(moduleID: battery.id, key: "connected", priority: .high, lifetime: .timed(.seconds(3)))
        model.apply(.show(charging), from: battery.id)
        #expect(model.compactSideWidth == battery.compactWidth(for: charging))
        #expect(model.bodySize.width == 185 + 2 * model.compactSideWidth)
        model.stopModules()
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
