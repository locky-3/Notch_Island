import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Kolejność i gotowość modułów")
struct ModuleOrderingTests {
    private let descriptors: [SettingsStore.ModuleDescriptor] = ["music", "battery", "timer", "weather"].map {
        .init(id: $0, name: $0, systemImage: "circle")
    }

    @Test func moveButtonsReorderAndPersist() {
        let defaults = UserDefaults.ephemeral()
        let settings = SettingsStore(defaults: defaults)
        settings.registerModules(descriptors)

        settings.moveModule("timer", by: -1)
        #expect(settings.modules.map(\.id) == ["music", "timer", "battery", "weather"])
        settings.moveModule("music", by: 1)
        #expect(settings.modules.map(\.id) == ["timer", "music", "battery", "weather"])
        settings.moveModule("battery", by: 10)    // na dół, nie dalej
        settings.moveModule("timer", by: -1)      // już na górze: bez zmian
        #expect(settings.modules.map(\.id) == ["timer", "music", "weather", "battery"])
        #expect(settings.modulePriority("timer") > settings.modulePriority("battery"))

        let reloaded = SettingsStore(defaults: defaults)
        reloaded.registerModules(descriptors)
        #expect(reloaded.modules.map(\.id) == ["timer", "music", "weather", "battery"])
    }

    @Test func enabledModuleWithoutPermissionIsWaiting() {
        let settings = SettingsStore.ephemeral()
        let calendar = SettingsStore.ModuleDescriptor(id: "calendar", name: "Kalendarz", systemImage: "calendar",
                                                      permissions: [.calendars, .reminders], isEnabledByDefault: false)
        let weather = SettingsStore.ModuleDescriptor(id: WeatherModule.identifier, name: "Pogoda", systemImage: "cloud.sun",
                                                     permissions: [.location], isEnabledByDefault: false)
        settings.registerModules([calendar, weather])
        let checker = MockPermissionChecker(statuses: [.calendars: .notDetermined, .reminders: .granted, .location: .denied])
        let activation = ModuleActivation(settings: settings, permissions: PermissionCenter(checker: checker))

        #expect(!activation.isWaitingForPermission(calendar))   // wyłączony
        settings.setModule("calendar", enabled: true)
        #expect(activation.isWaitingForPermission(calendar))

        settings.setModule(WeatherModule.identifier, enabled: true)
        #expect(activation.isWaitingForPermission(weather))
        settings.weatherCity = "Gdańsk"                           // miasto zamiast lokalizacji
        #expect(!activation.isWaitingForPermission(weather))
    }
}
