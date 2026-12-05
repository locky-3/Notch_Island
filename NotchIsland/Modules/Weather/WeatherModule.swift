import SwiftUI

@MainActor
@Observable
final class WeatherModule: IslandModule {
    static let identifier = "weather"

    let id = WeatherModule.identifier
    let name = "Pogoda"
    let systemImage = "cloud.sun"
    let permissions: [AppPermission] = [.location]

    private(set) var forecast: WeatherForecast?
    private(set) var error: String?
    private(set) var isRefreshing = false

    @ObservationIgnored private let activities = ActivityChannel(moduleID: WeatherModule.identifier)
    @ObservationIgnored private let service: any WeatherServicing
    @ObservationIgnored private let location: any WeatherLocating
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let permissionCenter: PermissionCenter
    @ObservationIgnored private let status: WeatherLookupStatus
    @ObservationIgnored private var currentSource: WeatherSource?
    @ObservationIgnored private var hasLocationAccess = false
    @ObservationIgnored private var observationID: UUID?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var intervalTask: Task<Void, Never>?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any WeatherServicing = WeatherService(),
         location: any WeatherLocating = SystemWeatherLocation(),
         settings: SettingsStore = .shared,
         permissionCenter: PermissionCenter = .shared,
         status: WeatherLookupStatus = .shared) {
        self.status = status
        self.service = service
        self.location = location
        self.settings = settings
        self.permissionCenter = permissionCenter
    }

    deinit {
        refreshTask?.cancel()
        intervalTask?.cancel()
        wakeTask?.cancel()
    }

    func start() {
        guard observationID == nil else { return }
        let id = UUID()
        observationID = id
        permissionCenter.refresh()
        observeSettings(id: id)

        intervalTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30 * 60)) } catch { return }
                self?.refresh()
            }
        }

        let wakes = NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification)
        wakeTask = Task { [weak self] in
            for await _ in wakes {
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    func stop() {
        observationID = nil
        currentSource = nil
        intervalTask?.cancel()
        intervalTask = nil
        wakeTask?.cancel()
        wakeTask = nil
        cancelRefresh()
        forecast = nil
        error = nil
        status.update(.idle)
        activities.endAll()
    }

    private func observeSettings(id: UUID) {
        guard observationID == id else { return }
        let (source, access) = withObservationTracking {
            let source = WeatherSource(city: settings.weatherCity)
            let access = source == .device && permissionCenter.status(of: .location) == .granted
            return (source, access)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeSettings(id: id) }
        }

        guard source != currentSource || access != hasLocationAccess else { return }
        cancelRefresh()
        currentSource = source
        hasLocationAccess = access
        forecast = nil
        error = nil
        activities.end("weather")
        refresh()
    }

    private func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        isRefreshing = false
        location.cancel()
    }

    private func refresh() {
        guard let source = currentSource, refreshTask == nil else { return }
        if source == .device && !hasLocationAccess {
            fail(WeatherError.locationUnavailable.localizedDescription)
            return
        }

        error = nil
        isRefreshing = true
        status.update(.loading)
        refreshTask = Task { [weak self, service, location] in
            let cached = await service.cached(for: source)
            guard !Task.isCancelled else { return }
            if let cached, self?.forecast == nil { self?.publish(cached) }
            do {
                let coordinate = source == .device ? try await location.coordinate() : nil
                let forecast = try await service.forecast(for: source, coordinate: coordinate)
                guard !Task.isCancelled else { return }
                self?.publish(forecast)
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail((error as? WeatherError ?? .serviceUnavailable).localizedDescription)
            }
            self?.isRefreshing = false
            self?.refreshTask = nil
        }
    }

    private func fail(_ message: String) {
        error = message
        status.update(.failed(message))
    }

    private func publish(_ forecast: WeatherForecast) {
        let first = self.forecast == nil
        self.forecast = forecast
        status.update(.found(place: forecast.place, degrees: forecast.current.degrees))
        if first { activities.show("weather", priority: .low, lifetime: .continuous) }
    }

    func compactLeading(for activity: Activity) -> some View {
        if let forecast {
            Image(systemName: forecast.current.symbol).accessibilityLabel("Pogoda")
        }
    }

    func compactTrailing(for activity: Activity) -> some View {
        if let forecast {
            Text("\(forecast.current.degrees)°")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .accessibilityLabel("\(forecast.current.degrees) stopni Celsjusza")
        }
    }

    func expandedView() -> some View {
        WeatherExpandedView(forecast: forecast, error: error, isRefreshing: isRefreshing)
    }
}
