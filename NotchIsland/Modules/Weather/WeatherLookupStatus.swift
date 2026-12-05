import Observation

/// Wynik ostatniego pobrania prognozy, widoczny w ustawieniach obok pola miasta.
/// Moduł Pogoda go ustawia, a ustawienia tylko czytają (nie znają instancji modułu).
@MainActor
@Observable
final class WeatherLookupStatus {
    static let shared = WeatherLookupStatus()

    enum State: Equatable {
        /// Moduł nie działa albo jeszcze niczego nie sprawdzał.
        case idle
        case loading
        case found(place: String, degrees: String)
        case failed(String)
    }

    private(set) var state: State = .idle

    func update(_ state: State) {
        guard state != self.state else { return }
        self.state = state
    }
}
