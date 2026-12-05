import SwiftUI

@MainActor
struct WeatherExpandedView: View {
    let forecast: WeatherForecast?
    let error: String?
    let isRefreshing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let forecast {
                HStack {
                    Label(forecast.place, systemImage: forecast.current.symbol)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(forecast.current.degrees)°C").monospacedDigit()
                    Spacer(minLength: 0)
                    if error != nil {
                        Text("Ostatni odczyt: \(forecast.fetchedAt, format: .dateTime.hour().minute())")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 5) {
                    ForEach(forecast.hourly) { reading in
                        VStack(spacing: 4) {
                            Text(reading.date, format: .dateTime.hour().minute())
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Image(systemName: reading.symbol)
                            Text(reading.temperature == nil ? "—" : "\(reading.degrees)°")
                                .font(.caption.monospacedDigit())
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .environment(\.timeZone, forecast.timeZone)
            } else if let error {
                Text(error).font(.callout).foregroundStyle(.secondary)
            } else if isRefreshing {
                ProgressView("Pobieranie pogody…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

@MainActor
struct WeatherSettingsView: View {
    var settings: SettingsStore
    var permissions: PermissionCenter
    var status: WeatherLookupStatus = .shared
    @State private var draft = ""
    @State private var requestingLocation = false

    var body: some View {
        Form {
            Section("Źródło prognozy") {
                TextField("Miasto", text: $draft, prompt: Text("np. Gdańsk, Polska"))
                    .onSubmit(saveCity)
                lookupResult
                HStack {
                    Button("Zapisz miasto") { saveCity() }
                        .disabled(WeatherSource(city: draft) == .device)
                    Button("Użyj lokalizacji Maca") {
                        draft = ""
                        settings.weatherCity = ""
                        if settings.isModuleEnabled(WeatherModule.identifier),
                           permissions.status(of: .location) != .granted {
                            requestingLocation = true
                            Task {
                                await permissions.request(.location)
                                requestingLocation = false
                            }
                        }
                    }
                    .disabled(requestingLocation)
                }
                switch WeatherSource(city: settings.weatherCity) {
                case .device:
                    Text("Bieżąca lokalizacja. Po włączeniu modułu Open-Meteo otrzymuje przybliżone współrzędne.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .city(let city):
                    Text("Wybrane miasto: \(city)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { draft = settings.weatherCity }
    }

    /// Wynik pobrania prognozy dla zapisanego źródła: inaczej błąd (np. nieznane miasto)
    /// byłby widoczny tylko na wyspie, a tam nie ma czego rozwinąć.
    @ViewBuilder
    private var lookupResult: some View {
        Group {
            if !settings.isModuleEnabled(WeatherModule.identifier) {
                Label("Moduł Pogoda jest wyłączony. Włącz go w zakładce Moduły, żeby sprawdzić prognozę.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            } else {
                switch status.state {
                case .idle:
                    EmptyView()
                case .loading:
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Sprawdzanie prognozy…").foregroundStyle(.secondary)
                    }
                case .found(let place, let degrees):
                    Label("Znaleziono: \(place), \(degrees)°", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func saveCity() {
        guard case .city(let city) = WeatherSource(city: draft) else { return }
        settings.weatherCity = city
    }
}
