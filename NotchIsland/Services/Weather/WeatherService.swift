import Foundation

protocol WeatherServicing: Sendable {
    func cached(for source: WeatherSource) async -> WeatherForecast?
    func forecast(for source: WeatherSource, coordinate: WeatherCoordinate?) async throws -> WeatherForecast
}

actor WeatherService: WeatherServicing {
    private let session: URLSession
    private let cacheURL: URL
    private var lastCity: (name: String, match: Place)?

    init(session: URLSession = .shared,
         cacheURL: URL = URL.cachesDirectory.appending(path: "NotchIsland/weather.json")) {
        self.session = session
        self.cacheURL = cacheURL
    }

    func cached(for source: WeatherSource) async -> WeatherForecast? {
        guard let data = try? Data(contentsOf: cacheURL),
              let saved = try? JSONDecoder().decode(CacheEntry.self, from: data),
              saved.source == source else { return nil }
        return saved.forecast
    }

    func forecast(for source: WeatherSource, coordinate: WeatherCoordinate?) async throws -> WeatherForecast {
        let point: WeatherCoordinate
        let label: String
        switch source {
        case .device:
            guard let coordinate else { throw WeatherError.locationUnavailable }
            point = coordinate
            label = "Bieżąca lokalizacja"
        case .city(let city):
            let match = try await geocode(city)
            point = WeatherCoordinate(latitude: match.latitude, longitude: match.longitude)
            label = [match.name, match.country].compactMap { $0 }.joined(separator: ", ")
        }

        let query = [
            URLQueryItem(name: "latitude", value: String(point.latitude)),
            URLQueryItem(name: "longitude", value: String(point.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "forecast_hours", value: "6"),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        let data = try await get(host: "api.open-meteo.com", path: "/v1/forecast", query: query)
        let forecast = try WeatherForecast.decode(data, place: label)
        try Task.checkCancellation()
        // The cache excludes device coordinates. It only stores display data.
        if let data = try? JSONEncoder().encode(CacheEntry(source: source, forecast: forecast)) {
            try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
        }
        return forecast
    }

    private func geocode(_ city: String) async throws -> Place {
        if let lastCity, lastCity.name == city { return lastCity.match }

        let data = try await get(host: "geocoding-api.open-meteo.com", path: "/v1/search", query: [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "pl")
        ])
        guard let place = try JSONDecoder().decode(Places.self, from: data).results?.first else {
            throw WeatherError.cityNotFound
        }
        lastCity = (city, place)
        return place
    }

    private func get(host: String, path: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = query
        guard let url = components.url else { throw WeatherError.serviceUnavailable }

        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw WeatherError.serviceUnavailable
        }
        return data
    }

    private struct CacheEntry: Codable {
        let source: WeatherSource
        let forecast: WeatherForecast
    }

    private struct Places: Decodable {
        let results: [Place]?
    }

    private struct Place: Decodable {
        let name: String
        let country: String?
        let latitude: Double
        let longitude: Double
    }
}

struct MockWeatherService: WeatherServicing {
    let sample: WeatherForecast
    /// Błąd zwracany zamiast prognozy (wtedy nie ma też pamięci podręcznej).
    var failure: WeatherError?

    func cached(for source: WeatherSource) async -> WeatherForecast? { failure == nil ? sample : nil }
    func forecast(for source: WeatherSource, coordinate: WeatherCoordinate?) async throws -> WeatherForecast {
        if let failure { throw failure }
        return sample
    }
}
