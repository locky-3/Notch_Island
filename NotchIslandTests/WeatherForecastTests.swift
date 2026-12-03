import Foundation
import Testing
@testable import NotchIsland

struct WeatherForecastTests {
    private static let forecastJSON = """
    {
      "timezone": "Europe/Warsaw",
      "current": {"time": 1767226500, "temperature_2m": -2.6, "weather_code": 73, "is_day": 0},
      "hourly": {
        "time": [1767225600, 1767229200, 1767232800, 1767236400, 1767240000, 1767243600, 1767247200],
        "temperature_2m": [-2.7, -2.8, null, -2.9, -3.1, -3.0, -2.8],
        "weather_code": [73, 71, null, 3, 0, 2, 1],
        "is_day": [0, 0, 0, 0, 0, 1, 1]
      }
    }
    """

    @Test func decodesSixHourlySlotsAndPreservesMissingReadings() throws {
        let forecast = try WeatherForecast.decode(Data(Self.forecastJSON.utf8), place: "Warszawa")
        #expect(forecast.place == "Warszawa")
        #expect(forecast.timeZone.identifier == "Europe/Warsaw")
        #expect(forecast.current.temperature == -2.6)
        #expect(forecast.current.symbol == "cloud.snow")
        #expect(forecast.hourly.count == 6)
        #expect(forecast.hourly[2].temperature == nil)
        #expect(forecast.hourly[2].symbol == "questionmark")
        #expect(forecast.hourly[4].symbol == "moon.stars")
        #expect(forecast.hourly[5].symbol == "cloud.sun")
    }

    @Test func rejectsMismatchedHourlyArrays() {
        let malformed = Self.forecastJSON.replacingOccurrences(of: "73, 71, null, 3, 0, 2, 1", with: "73")
        #expect(throws: WeatherError.invalidForecast) {
            try WeatherForecast.decode(Data(malformed.utf8), place: "Warszawa")
        }
    }

    @Test func selectsManualCityOnlyWhenProvided() {
        #expect(WeatherSource(city: "   ") == .device)
        #expect(WeatherSource(city: "  Gdańsk  ") == .city("Gdańsk"))
    }
}
