import CoreLocation

@MainActor
protocol WeatherLocating: AnyObject {
    func coordinate() async throws -> WeatherCoordinate
    func cancel()
}

@MainActor
final class SystemWeatherLocation: NSObject, CLLocationManagerDelegate, WeatherLocating {
    private var manager: CLLocationManager?
    private var pending: CheckedContinuation<WeatherCoordinate, any Error>?
    private var timeout: Task<Void, Never>?

    func coordinate() async throws -> WeatherCoordinate {
        try Task.checkCancellation()
        cancel()

        let manager = CLLocationManager()
        guard manager.authorizationStatus == .authorizedAlways else {
            throw WeatherError.locationUnavailable
        }

        self.manager = manager
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.delegate = self
        let id = ObjectIdentifier(manager)
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.finish(id: id, .failure(WeatherError.locationUnavailable))
            }
            manager.requestLocation()
        }
    }

    func cancel() {
        guard let manager else { return }
        finish(id: ObjectIdentifier(manager), .failure(CancellationError()))
    }

    private func finish(id: ObjectIdentifier, _ result: Result<WeatherCoordinate, any Error>) {
        guard let manager, ObjectIdentifier(manager) == id else { return }
        timeout?.cancel()
        timeout = nil
        manager.delegate = nil
        manager.stopUpdatingLocation()
        self.manager = nil
        let continuation = pending
        pending = nil
        continuation?.resume(with: result)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let id = ObjectIdentifier(manager)
        guard let point = locations.last(where: { $0.horizontalAccuracy >= 0 })?.coordinate else {
            Task { @MainActor in finish(id: id, .failure(WeatherError.locationUnavailable)) }
            return
        }
        // Send coarse coordinates even if Core Location returns a more precise fix.
        let coordinate = WeatherCoordinate(
            latitude: (point.latitude * 50).rounded() / 50,
            longitude: (point.longitude * 50).rounded() / 50
        )
        Task { @MainActor in finish(id: id, .success(coordinate)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let id = ObjectIdentifier(manager)
        Task { @MainActor in finish(id: id, .failure(WeatherError.locationUnavailable)) }
    }
}
