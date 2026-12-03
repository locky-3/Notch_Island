import Foundation
import Testing
@testable import NotchIsland

/// View model + DemoModule: strumień aktywności, wybór priorytetu, wygasanie, wyłączanie modułu.
@MainActor
@Suite("Moduły i view model")
struct ModuleIntegrationTests {
    /// Czeka, aż warunek się spełni (strumienie aktywności dostarczają zdarzenia asynchronicznie).
    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    @Test func demoModuleShowsContinuousActivityAfterStart() async {
        let model = IslandViewModel(settings: .ephemeral())
        let demo = DemoModule()
        model.setModules([demo])

        #expect(await waitUntil { model.currentActivity?.key == DemoModule.idleKey })
        #expect(model.state == .compact)
        #expect(model.currentModule === demo)
        model.stopModules()
    }

    @Test func timedAlertInterruptsAndExpires() async {
        let model = IslandViewModel(settings: .ephemeral())
        let demo = DemoModule()
        model.setModules([demo])
        #expect(await waitUntil { model.currentActivity?.key == DemoModule.idleKey })

        demo.triggerAlert(for: .milliseconds(100))
        #expect(await waitUntil { model.currentActivity?.key == DemoModule.alertKey })
        #expect(await waitUntil { model.currentActivity?.key == DemoModule.idleKey })
        model.stopModules()
    }

    @Test func endingLastActivityCollapsesIsland() async {
        let model = IslandViewModel(settings: .ephemeral())
        let demo = DemoModule()
        model.setModules([demo])
        #expect(await waitUntil { model.state == .compact })

        demo.setShowsIdleActivity(false)
        #expect(await waitUntil { model.state == .collapsed })
        model.stopModules()
    }

    @Test func disablingModuleStopsItAndRemovesItsActivities() async {
        let model = IslandViewModel(settings: .ephemeral())
        let demo = DemoModule()
        model.setModules([demo])
        #expect(await waitUntil { model.state == .compact })

        model.settings.setModule(demo.id, enabled: false)
        #expect(await waitUntil { model.state == .collapsed })
        #expect(!demo.showsIdleActivity)
        #expect(model.enabledModules.isEmpty)

        // Zdarzenia wyłączonego modułu są ignorowane.
        demo.triggerAlert()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.currentActivity == nil)
        model.stopModules()
    }

    @Test func expandingSelectsModuleOfCurrentActivity() async {
        let model = IslandViewModel(settings: .ephemeral(hoverDelayMilliseconds: 0))
        model.setModules([DemoModule()])
        #expect(await waitUntil { model.currentActivity != nil })

        model.setHovering(true)
        #expect(await waitUntil { model.state == .expanded })
        #expect(model.selectedModuleID == DemoModule().id)
        #expect(model.selectedModule?.id == DemoModule().id)

        model.setHovering(false)
        #expect(model.state == .compact)
        model.stopModules()
    }

    @Test func reenablingModuleStartsItAgain() async {
        let model = IslandViewModel(settings: .ephemeral())
        let demo = DemoModule()
        model.setModules([demo])
        #expect(await waitUntil { model.state == .compact })

        model.settings.setModule(demo.id, enabled: false)
        #expect(await waitUntil { model.state == .collapsed })
        model.settings.setModule(demo.id, enabled: true)
        #expect(await waitUntil { model.state == .compact && demo.showsIdleActivity })
        model.stopModules()
    }

    @Test func moduleDisabledInSettingsIsNotStarted() async throws {
        let settings = SettingsStore.ephemeral()
        settings.setModule("demo", enabled: false)
        let model = IslandViewModel(settings: settings)
        let demo = DemoModule()
        model.setModules([demo])
        try await Task.sleep(for: .milliseconds(50))
        #expect(!demo.showsIdleActivity)
        #expect(model.state == .collapsed)
        #expect(settings.modules.map(\.id) == ["demo"])
        model.stopModules()
    }
}
