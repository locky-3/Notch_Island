import SwiftUI

/// Okno ustawień: Ogólne, Moduły, Muzyka, O aplikacji.
struct SettingsView: View {
    @Bindable var settings: SettingsStore
    var permissions: PermissionCenter = .shared
    var launchAtLogin: LaunchAtLogin = .shared

    var body: some View {
        TabView {
            Tab("Ogólne", systemImage: "gearshape") {
                GeneralSettingsView(settings: settings, launchAtLogin: launchAtLogin)
            }
            Tab("Moduły", systemImage: "square.grid.2x2") {
                ModulesSettingsView(activation: ModuleActivation(settings: settings, permissions: permissions))
            }
            Tab("Muzyka", systemImage: "music.note") {
                MusicSettingsView(settings: settings)
            }
            Tab("Zdarzenia", systemImage: "sparkles") {
                EventsSettingsView(settings: settings)
            }
            Tab("Minutnik", systemImage: "timer") {
                TimerSettingsView(settings: settings)
            }
            Tab("Pogoda", systemImage: "cloud.sun") {
                WeatherSettingsView(settings: settings, permissions: permissions)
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
    let launchAtLogin: LaunchAtLogin

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Uruchamiaj przy logowaniu",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { try? launchAtLogin.setEnabled($0) }
                    )
                )
                if launchAtLogin.requiresApproval {
                    HStack {
                        Text("macOS czeka na potwierdzenie w Ustawieniach systemowych.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Otwórz") { launchAtLogin.openSystemSettings() }
                            .controlSize(.small)
                    }
                }
                if let error = launchAtLogin.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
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
                Toggle("Ukrywaj na pełnym ekranie (filmy, YouTube, Netflix)", isOn: $settings.hideInFullScreen)
                Text("Na monitorze bez notcha wyspa jest pigułką u góry ekranu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ModulesSettingsView: View {
    @State var activation: ModuleActivation

    private var settings: SettingsStore { activation.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            List {
                ForEach(settings.modules) { module in
                    ModuleRow(module: module, activation: activation)
                }
                .onMove { settings.moveModules(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            Text("Przeciągnij, żeby zmienić kolejność: moduł wyżej wygrywa, gdy dwa chcą się pokazać naraz. Wyłączony moduł nie działa w tle. O uprawnienia pytamy dopiero przy włączaniu modułu.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .onAppear { activation.permissions.refresh() }
        .sheet(item: Binding(get: { activation.pending }, set: { if $0 == nil { activation.cancel() } })) { module in
            PermissionOnboardingView(module: module, activation: activation)
        }
    }
}

private struct ModuleRow: View {
    let module: SettingsStore.ModuleDescriptor
    let activation: ModuleActivation

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
            Image(systemName: module.systemImage)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(module.name)
                if !module.permissions.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(module.permissions) { permission in
                            PermissionBadge(permission: permission, status: activation.permissions.status(of: permission))
                        }
                    }
                }
            }
            Spacer()
            Toggle(
                module.name,
                isOn: Binding(
                    get: { activation.settings.isModuleEnabled(module.id) },
                    set: { activation.setEnabled($0, for: module) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(.vertical, 2)
    }
}

private struct PermissionBadge: View {
    let permission: AppPermission
    let status: PermissionStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(permission.title)
            if status == .denied {
                Button("Ustawienia") { NSWorkspace.shared.open(permission.settingsURL) }
                    .buttonStyle(.link)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("\(permission.title): \(status.title)")
    }

    private var icon: String {
        switch status {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.circle.fill"
        case .notDetermined, .unknown: "questionmark.circle"
        case .unavailable: "minus.circle"
        }
    }

    private var color: Color {
        switch status {
        case .granted: .green
        case .denied: .red
        case .notDetermined, .unknown: .orange
        case .unavailable: .secondary
        }
    }
}

/// Wyjaśnienie przed systemowym pytaniem o zgodę.
private struct PermissionOnboardingView: View {
    let module: SettingsStore.ModuleDescriptor
    let activation: ModuleActivation

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Włącz moduł \(module.name)", systemImage: module.systemImage)
                .font(.title3.bold())

            Text("Ten moduł potrzebuje dostępu do:")
            ForEach(activation.permissions.missing(module.permissions)) { permission in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: permission.systemImage)
                        .font(.title3)
                        .frame(width: 26)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(permission.title).bold()
                        Text(permission.explanation)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("Po kliknięciu „Kontynuuj” macOS zapyta o zgodę. Możesz ją zmienić w każdej chwili w Ustawieniach systemowych.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Anuluj") { activation.cancel() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(activation.isRequesting)
                Button("Kontynuuj") {
                    Task { await activation.confirm() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(activation.isRequesting)
            }
        }
        .padding(24)
        .frame(width: 440)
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

private struct EventsSettingsView: View {
    let settings: SettingsStore

    var body: some View {
        Form {
            Section("Pokazuj na wyspie") {
                ForEach(SystemEventKind.allCases) { kind in
                    Toggle(kind.title, isOn: Binding(
                        get: { settings.isEventKindEnabled(kind) },
                        set: { settings.setEventKind(kind, enabled: $0) }
                    ))
                }
            }
            Text("Działa, gdy moduł „Zdarzenia systemowe” jest włączony w zakładce Moduły. Ze schowka czytamy tylko rodzaj danych (tekst, obraz, plik, hasło), nigdy treść.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
    }
}

private struct TimerSettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Section("Pomodoro") {
                Stepper("Skupienie: \(settings.timerFocusMinutes) min", value: $settings.timerFocusMinutes, in: TimerState.minuteRange)
                Stepper("Krótka przerwa: \(settings.timerShortBreakMinutes) min", value: $settings.timerShortBreakMinutes, in: TimerState.minuteRange)
                Stepper("Długa przerwa (co 4. cykl): \(settings.timerLongBreakMinutes) min", value: $settings.timerLongBreakMinutes, in: TimerState.minuteRange)
            }
            Text("Minutnik i Pomodoro uruchamiasz z ikony NotchIsland na pasku menu. Na wyspie widać tylko trwające odliczanie.")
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
