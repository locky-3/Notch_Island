import SwiftUI

/// Okno ustawień: Ogólne, Moduły, Muzyka, O aplikacji.
struct SettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        TabView {
            Tab("Ogólne", systemImage: "gearshape") {
                GeneralSettingsView(settings: settings)
            }
            Tab("Moduły", systemImage: "square.grid.2x2") {
                ModulesSettingsView(settings: settings)
            }
            Tab("Muzyka", systemImage: "music.note") {
                MusicSettingsView(settings: settings)
            }
            Tab("O aplikacji", systemImage: "info.circle") {
                AboutView()
            }
        }
        .frame(width: 520, height: 400)
    }
}

private struct GeneralSettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Section {
                Toggle("Uruchamiaj przy logowaniu", isOn: $settings.launchAtLogin)
                    .disabled(true)
                Text("Dostępne w kolejnej wersji.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Wyspa") {
                LabeledContent("Opóźnienie rozwinięcia") {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { Double(settings.hoverDelayMilliseconds) },
                                set: { settings.hoverDelayMilliseconds = Int($0) }
                            ),
                            in: Double(SettingsStore.hoverDelayRange.lowerBound)...Double(SettingsStore.hoverDelayRange.upperBound),
                            step: 50
                        )
                        .frame(width: 180)
                        Text("\(settings.hoverDelayMilliseconds) ms")
                            .monospacedDigit()
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                Toggle("Pokazuj na ekranach bez notcha", isOn: $settings.showOnScreensWithoutNotch)
                Text("Na monitorze bez notcha wyspa jest pigułką u góry ekranu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ModulesSettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            List {
                ForEach(settings.modules) { module in
                    HStack {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary)
                        Image(systemName: module.systemImage)
                            .frame(width: 22)
                        Text(module.name)
                        Spacer()
                        Toggle(
                            module.name,
                            isOn: Binding(
                                get: { settings.isModuleEnabled(module.id) },
                                set: { settings.setModule(module.id, enabled: $0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    .padding(.vertical, 2)
                }
                .onMove { settings.moveModules(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            Text("Przeciągnij, żeby zmienić kolejność: moduł wyżej wygrywa, gdy dwa chcą się pokazać naraz. Wyłączony moduł nie działa w tle.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
    }
}

private struct MusicSettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Picker("Źródło danych", selection: $settings.nowPlayingSourceMode) {
                ForEach(NowPlayingSourceMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
            Text("Automatycznie: MediaRemote (także przeglądarki), a gdy nie działa — AppleScript dla Spotify i Muzyki. Tylko AppleScript: wyłącznie Spotify i Muzyka.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
    }
}

private struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "capsule.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
            Text("NotchIsland").font(.title.bold())
            Text("Wersja \(version)").foregroundStyle(.secondary)
            Text("Dynamic Island dla notcha MacBooka. Open source, licencja MIT.")
            Text("Dane o odtwarzaniu: mediaremote-adapter (ungive).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

#Preview {
    let settings = SettingsStore(defaults: UserDefaults(suiteName: "preview")!)
    settings.registerModules([
        .init(id: "music", name: "Muzyka", systemImage: "music.note"),
        .init(id: "battery", name: "Bateria", systemImage: "battery.100percent"),
    ])
    return SettingsView(settings: settings)
}
