import Foundation

enum WeatherSource: Equatable, Codable, Sendable {
    case device
    case city(String)

    init(city: String) {
        let city = city.trimmingCharacters(in: .whitespacesAndNewlines)
        self = city.isEmpty ? .device : .city(city)
    }
}

struct WeatherCoordinate: Sendable {
    let latitude: Double
    let longitude: Double
}

enum WeatherError: LocalizedError, Equatable {
    case locationUnavailable
    case cityNotFound
    case serviceUnavailable
    case invalidForecast

    var errorDescription: String? {
        switch self {
        case .locationUnavailable: "Lokalizacja jest niedostępna. Wpisz miasto w ustawieniach Pogody."
        case .cityNotFound: "Nie znaleziono miasta. Sprawdź nazwę w ustawieniach Pogody."
        case .serviceUnavailable, .invalidForecast: "Nie udało się odświeżyć prognozy."
        }
    }
}

struct WeatherReading: Identifiable, Codable, Sendable {
    let date: Date
    let temperature: Double?
    let code: Int?
    let isDay: Bool

    var id: Date { date }

    var symbol: String {
        switch code {
        case 0: isDay ? "sun.max" : "moon.stars"
        case 1, 2: isDay ? "cloud.sun" : "cloud.moon"
        case 3: "cloud"
        case 45, 48: "cloud.fog"
        case 51, 53, 55: "cloud.drizzle"
        case 56, 57, 66, 67: "cloud.sleet"
        case 61, 63, 80, 81: "cloud.rain"
        case 65, 82: "cloud.heavyrain"
        case 71, 73, 75, 77, 85, 86: "cloud.snow"
        case 95: "cloud.bolt"
        case 96, 99: "cloud.bolt.rain"
        default: "questionmark"
        }
    }

    var degrees: String {
        guard let temperature, temperature.isFinite else { return "—" }
        return temperature.formatted(.number.precision(.fractionLength(0)))
    }
}

struct WeatherForecast: Codable, Sendable {
    let place: String
    let timeZone: TimeZone
    let current: WeatherReading
    let hourly: [WeatherReading]
    let fetchedAt: Date

    static func decode(_ data: Data, place: String) throws -> Self {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hours = response.hourly
        guard hours.time.count >= 6,
              hours.temperature.count == hours.time.count,
              hours.weatherCode.count == hours.time.count,
              hours.isDay.count == hours.time.count,
              let zone = TimeZone(identifier: response.timezone) else { throw WeatherError.invalidForecast }

        return Self(
            place: place, timeZone: zone,
            current: WeatherReading(
                date: Date(timeIntervalSince1970: response.current.time),
                temperature: response.current.temperature, code: response.current.weatherCode,
                isDay: response.current.isDay == 1
            ),
            hourly: hours.time.prefix(6).indices.map { index in
                WeatherReading(
                    date: Date(timeIntervalSince1970: hours.time[index]),
                    temperature: hours.temperature[index], code: hours.weatherCode[index],
                    isDay: hours.isDay[index] == 1
                )
            },
            fetchedAt: .now
        )
    }

    private struct Response: Decodable {
        let timezone: String
        let current: Current
        let hourly: Hourly

        struct Current: Decodable {
            let time: TimeInterval
            let temperature: Double?
            let weatherCode: Int?
            let isDay: Int?

            enum CodingKeys: String, CodingKey {
                case time
                case temperature = "temperature_2m"
                case weatherCode = "weather_code"
                case isDay = "is_day"
            }
        }

        struct Hourly: Decodable {
            let time: [TimeInterval]
            let temperature: [Double?]
            let weatherCode: [Int?]
            let isDay: [Int?]

            enum CodingKeys: String, CodingKey {
                case time
                case temperature = "temperature_2m"
                case weatherCode = "weather_code"
                case isDay = "is_day"
            }
        }
    }
}
