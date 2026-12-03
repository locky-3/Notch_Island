import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Uprawnienia i włączanie modułów")
struct PermissionOnboardingTests {
    private let plain = SettingsStore.ModuleDescriptor(id: "battery", name: "Bateria", systemImage: "battery.100percent")
    private let calendar = SettingsStore.ModuleDescriptor(
        id: "calendar", name: "Kalendarz", systemImage: "calendar",
        permissions: [.calendars, .reminders], isEnabledByDefault: false
    )

    private func makeActivation(
        _ statuses: [AppPermission: PermissionStatus] = [:]
    ) -> (ModuleActivation, MockPermissionChecker) {
        let settings = SettingsStore.ephemeral()
        settings.registerModules([plain, calendar])
        let checker = MockPermissionChecker(statuses: statuses)
        return (ModuleActivation(settings: settings, permissions: PermissionCenter(checker: checker)), checker)
    }

    @Test func modulesNeedingPermissionsStartDisabled() {
        let defaults = UserDefaults.ephemeral()
        let store = SettingsStore(defaults: defaults)
        store.registerModules([plain, calendar])
        #expect(store.isModuleEnabled("battery"))
        #expect(!store.isModuleEnabled("calendar"))

        // Raz włączony przez użytkownika nie wyłącza się przy kolejnym starcie.
        store.setModule("calendar", enabled: true)
        let restarted = SettingsStore(defaults: defaults)
        restarted.registerModules([plain, calendar])
        #expect(restarted.isModuleEnabled("calendar"))
    }

    @Test func moduleWithoutPermissionsTogglesImmediately() {
        let (activation, checker) = makeActivation()
        activation.setEnabled(false, for: plain)
        #expect(!activation.settings.isModuleEnabled("battery"))
        activation.setEnabled(true, for: plain)
        #expect(activation.settings.isModuleEnabled("battery"))
        #expect(activation.pending == nil)
        #expect(checker.requested.isEmpty)
    }

    @Test func explanationComesBeforeSystemPrompt() async {
        let (activation, checker) = makeActivation()
        checker.responses = [.calendars: .granted, .reminders: .denied]

        activation.setEnabled(true, for: calendar)
        #expect(activation.pending == calendar)
        #expect(checker.requested.isEmpty)   // system jeszcze nie pytany
        #expect(!activation.settings.isModuleEnabled("calendar"))

        await activation.confirm()
        #expect(checker.requested == [.calendars, .reminders])
        #expect(activation.settings.isModuleEnabled("calendar"))
        #expect(activation.pending == nil)
        #expect(activation.permissions.status(of: .calendars) == .granted)
        #expect(activation.permissions.status(of: .reminders) == .denied)
    }

    @Test func cancellingLeavesModuleDisabled() {
        let (activation, checker) = makeActivation()
        activation.setEnabled(true, for: calendar)
        activation.cancel()
        #expect(activation.pending == nil)
        #expect(!activation.settings.isModuleEnabled("calendar"))
        #expect(checker.requested.isEmpty)
    }

    @Test func onlyMissingPermissionsAreRequested() async {
        let (activation, checker) = makeActivation([.calendars: .granted])
        activation.setEnabled(true, for: calendar)
        await activation.confirm()
        #expect(checker.requested == [.reminders])
    }

    @Test func alreadyGrantedPermissionsSkipExplanation() {
        let (activation, checker) = makeActivation([.calendars: .granted, .reminders: .granted])
        activation.setEnabled(true, for: calendar)
        #expect(activation.pending == nil)
        #expect(activation.settings.isModuleEnabled("calendar"))
        #expect(checker.requested.isEmpty)
    }

    @Test func noPromptWithoutUsageDescription() async throws {
        // Framework systemowy nie ma kluczy NS…UsageDescription: o zgodę nie wolno pytać
        // (EventKit zamknąłby aplikację).
        let bundle = try #require(Bundle(path: "/System/Library/Frameworks/Foundation.framework"))
        let checker = SystemPermissionChecker(bundle: bundle)
        for permission in [AppPermission.calendars, .reminders, .location, .automation] {
            #expect(checker.status(of: permission) == .unavailable)
        }
        await checker.request(.calendars)
    }

    @Test func modulesDeclarePermissions() {
        #expect(DemoModule().permissions.isEmpty)
        #expect(DemoModule().isEnabledByDefault)
        let music = MusicModule(provider: MockNowPlayingProvider())
        #expect(music.permissions == [.automation])
        #expect(music.isEnabledByDefault)
    }

    @Test func viewModelRegistersPermissionsInSettings() {
        let settings = SettingsStore.ephemeral()
        let model = IslandViewModel(settings: settings)
        model.setModules([MusicModule(provider: MockNowPlayingProvider())])
        #expect(settings.modules.first?.permissions == [.automation])
        #expect(settings.isModuleEnabled("music"))
        model.stopModules()
    }

    @Test func everyPermissionHasCopyAndSettingsLink() {
        for permission in AppPermission.allCases {
            #expect(!permission.title.isEmpty)
            #expect(!permission.explanation.isEmpty)
            #expect(permission.settingsURL.scheme == "x-apple.systempreferences")
        }
    }
}
