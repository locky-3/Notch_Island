import Foundation
import Testing
@testable import NotchIsland

extension SettingsStore {
    /// Ustawienia na osobnym, pustym `UserDefaults` — testy nie ruszają prawdziwych.
    static func ephemeral(hoverDelayMilliseconds: Int? = nil) -> SettingsStore {
        let store = SettingsStore(defaults: .ephemeral())
        if let hoverDelayMilliseconds { store.hoverDelayMilliseconds = hoverDelayMilliseconds }
        return store
    }
}

extension UserDefaults {
    static func ephemeral() -> UserDefaults {
        let name = "NotchIslandTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

@MainActor
@Suite("SettingsStore")
struct SettingsStoreTests {
    private let music = SettingsStore.ModuleDescriptor(id: "music", name: "Muzyka", systemImage: "music.note")
    private let battery = SettingsStore.ModuleDescriptor(id: "battery", name: "Bateria", systemImage: "battery.100percent")
    private let timer = SettingsStore.ModuleDescriptor(id: "timer", name: "Timer", systemImage: "timer")

    @Test func defaults() {
        let store = SettingsStore.ephemeral()
        #expect(store.hoverDelayMilliseconds == 150)
        #expect(store.hoverDelay == .milliseconds(150))
        #expect(store.showOnScreensWithoutNotch)
        #expect(store.hideInFullScreen)
        #expect(store.nowPlayingSourceMode == .auto)
        #expect(store.isModuleEnabled("anything"))
    }

    @Test func settingsSurviveRestart() {
        let defaults = UserDefaults.ephemeral()
        let first = SettingsStore(defaults: defaults)
        first.registerModules([music, battery])
        first.hoverDelayMilliseconds = 300
        first.showOnScreensWithoutNotch = false
        first.hideInFullScreen = false
        first.nowPlayingSourceMode = .appleScriptOnly
        first.setModule("battery", enabled: false)
        first.moveModules(fromOffsets: IndexSet(integer: 1), toOffset: 0)

        let second = SettingsStore(defaults: defaults)
        second.registerModules([music, battery])
        #expect(second.hoverDelayMilliseconds == 300)
        #expect(!second.showOnScreensWithoutNotch)
        #expect(!second.hideInFullScreen)
        #expect(second.nowPlayingSourceMode == .appleScriptOnly)
        #expect(!second.isModuleEnabled("battery"))
        #expect(second.isModuleEnabled("music"))
        #expect(second.modules.map(\.id) == ["battery", "music"])
    }

    @Test func orderDefinesPriority() {
        let store = SettingsStore.ephemeral()
        store.registerModules([music, battery, timer])
        #expect(store.modulePriority("music") > store.modulePriority("battery"))
        #expect(store.modulePriority("battery") > store.modulePriority("timer"))
        #expect(store.modulePriority("unknown") == 0)

        store.moveModules(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(store.modules.map(\.id) == ["timer", "music", "battery"])
        #expect(store.modulePriority("timer") > store.modulePriority("music"))
    }

    @Test func weatherSourceAndPomodoroDurationsSurviveReload() {
        let defaults = UserDefaults.ephemeral()
        let settings = SettingsStore(defaults: defaults)
        settings.weatherCity = "Gdańsk"
        settings.timerFocusMinutes = 40
        settings.timerShortBreakMinutes = 8
        settings.timerLongBreakMinutes = 20

        let reloaded = SettingsStore(defaults: defaults)
        #expect(WeatherSource(city: reloaded.weatherCity) == .city("Gdańsk"))
        #expect(reloaded.timerFocusMinutes == 40)
        #expect(reloaded.timerShortBreakMinutes == 8)
        #expect(reloaded.timerLongBreakMinutes == 20)

        reloaded.weatherCity = ""
        #expect(WeatherSource(city: SettingsStore(defaults: defaults).weatherCity) == .device)
    }

    @Test(arguments: SystemEventKind.allCases)
    func eventPreferenceSurvivesReload(kind: SystemEventKind) {
        let defaults = UserDefaults.ephemeral()
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.isEventKindEnabled(kind))

        settings.setEventKind(kind, enabled: false)
        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.disabledEventKinds == [kind])

        reloaded.setEventKind(kind, enabled: true)
        #expect(SettingsStore(defaults: defaults).disabledEventKinds.isEmpty)
    }

    @Test func newModulesAreAppendedAndRemovedOnesKeepTheirPlace() {
        let defaults = UserDefaults.ephemeral()
        let store = SettingsStore(defaults: defaults)
        store.registerModules([music, battery])
        store.moveModules(fromOffsets: IndexSet(integer: 1), toOffset: 0)   // battery, music

        // Nowa wersja: doszedł timer, muzyki chwilowo nie ma.
        store.registerModules([music, battery, timer].filter { $0.id != "music" })
        #expect(store.modules.map(\.id) == ["battery", "timer"])
        store.moveModules(fromOffsets: IndexSet(integer: 1), toOffset: 0)   // timer, battery

        let restored = SettingsStore(defaults: defaults)
        restored.registerModules([music, battery, timer])
        #expect(restored.modules.map(\.id) == ["timer", "battery", "music"])
    }

    @Test func hoverDelayIsClamped() {
        let store = SettingsStore.ephemeral()
        store.hoverDelayMilliseconds = 10_000
        #expect(store.hoverDelay == .milliseconds(600))
        store.hoverDelayMilliseconds = -5
        #expect(store.hoverDelay == .zero)
    }
}
