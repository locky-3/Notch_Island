import Foundation
import Testing
@testable import NotchIsland

@MainActor
final class SpyWeatherLocation: WeatherLocating {
    private(set) var requests = 0
    func coordinate() async throws -> WeatherCoordinate {
        requests += 1
        return WeatherCoordinate(latitude: 52.2, longitude: 21.0)
    }
    func cancel() {}
}

@MainActor
@Suite("Moduł Pogoda")
struct WeatherModuleTests {
    private func sample() throws -> WeatherForecast {
        let json = """
        {"timezone": "Europe/Warsaw",
         "current": {"time": 1796320800, "temperature_2m": 1.5, "weather_code": 3, "is_day": 0},
         "hourly": {"time": [1796320800, 1796324400, 1796328000, 1796331600, 1796335200, 1796338800],
                    "temperature_2m": [1.5, 1.6, 1.8, 1.9, 1.9, 1.8],
                    "weather_code": [3, 3, 61, 61, 2, 0], "is_day": [0, 0, 0, 0, 0, 0]}}
        """
        return try WeatherForecast.decode(Data(json.utf8), place: "Gdańsk, Polska")
    }

    @Test(.timeLimit(.minutes(1)))
    func cityForecastShowsActivityWithoutLocation() async throws {
        let settings = SettingsStore.ephemeral()
        settings.weatherCity = "Gdańsk"
        let location = SpyWeatherLocation()
        let module = WeatherModule(
            service: MockWeatherService(sample: try sample()), location: location, settings: settings,
            permissionCenter: PermissionCenter(checker: MockPermissionChecker(statuses: [.location: .denied]))
        )
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()

        #expect(await updates.next() == .end(key: "weather"))
        guard case .show(let activity)? = await updates.next() else {
            Issue.record("brak aktywności")
            return
        }
        #expect(activity.priority == .low)
        #expect(await eventually { module.forecast?.place == "Gdańsk, Polska" })
        #expect(location.requests == 0)
        module.stop()
        #expect(module.forecast == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func lookupResultIsVisibleInSettings() async throws {
        let settings = SettingsStore.ephemeral()
        settings.weatherCity = "Nieistniejące"
        let status = WeatherLookupStatus()
        let module = WeatherModule(
            service: MockWeatherService(sample: try sample(), failure: .cityNotFound),
            location: SpyWeatherLocation(), settings: settings,
            permissionCenter: PermissionCenter(checker: MockPermissionChecker(statuses: [.location: .denied])),
            status: status
        )
        module.start()
        // Pierwsze wyszukiwanie się nie udaje: błąd trafia do ustawień, choć wyspa nie ma aktywności.
        #expect(await eventually { status.state == .failed(WeatherError.cityNotFound.localizedDescription) })
        #expect(module.forecast == nil)
        module.stop()
        #expect(status.state == .idle)

        let found = WeatherLookupStatus()
        let working = WeatherModule(
            service: MockWeatherService(sample: try sample()), location: SpyWeatherLocation(), settings: settings,
            permissionCenter: PermissionCenter(checker: MockPermissionChecker(statuses: [.location: .denied])),
            status: found
        )
        working.start()
        #expect(await eventually { found.state == .found(place: "Gdańsk, Polska", degrees: try! sample().current.degrees) })
        working.stop()
    }

    @Test func withoutCityAndLocationAccessShowsHint() {
        let location = SpyWeatherLocation()
        let module = WeatherModule(
            service: MockWeatherService(sample: try! sample()), location: location,
            settings: .ephemeral(),
            permissionCenter: PermissionCenter(checker: MockPermissionChecker(statuses: [.location: .denied]))
        )
        module.start()
        #expect(module.error == WeatherError.locationUnavailable.localizedDescription)
        #expect(location.requests == 0)
        module.stop()
    }

    @Test func cityMakesLocationPermissionUnnecessary() {
        let settings = SettingsStore.ephemeral()
        let weather = SettingsStore.ModuleDescriptor(
            id: WeatherModule.identifier, name: "Pogoda", systemImage: "cloud.sun",
            permissions: [.location], isEnabledByDefault: false
        )
        settings.registerModules([weather])
        let activation = ModuleActivation(settings: settings, permissions: PermissionCenter(checker: MockPermissionChecker()))
        settings.weatherCity = "Kraków"
        activation.setEnabled(true, for: weather)
        #expect(activation.pending == nil)
        #expect(settings.isModuleEnabled(WeatherModule.identifier))
    }
}
