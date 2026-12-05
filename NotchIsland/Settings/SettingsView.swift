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
        // Wyższe okno: wszystkie moduły mieszczą się bez przewijania.
        .frame(width: 600, height: 580)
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
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(Array(settings.modules.enumerated()), id: \.element.id) { index, module in
                    ModuleRow(module: module, rank: index + 1, count: settings.modules.count, activation: activation)
                }
                .onMove { settings.moveModules(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            VStack(alignment: .leading, spacing: 4) {
                Text("Kolejność rozstrzyga tylko remisy: gdy dwa moduły chcą się pokazać z takim samym priorytetem (np. muzyka i pogoda w tle), wygrywa ten wyżej. Pilne rzeczy (głośność, krytyczna bateria, koniec minutnika) i krótkie zdarzenia zawsze mają pierwszeństwo.")
                Text("Zmieniaj kolejność strzałkami, z menu po kliknięciu prawym przyciskiem albo przeciągając wiersz. Wyłączony moduł nie działa w tle. O uprawnienia pytamy dopiero przy włączaniu modułu.")
            }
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
    let rank: Int
    let count: Int
    let activation: ModuleActivation

    private var settings: SettingsStore { activation.settings }
    private var isEnabled: Bool { settings.isModuleEnabled(module.id) }
    private var required: [AppPermission] { activation.requiredPermissions(for: module) }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("\(rank).")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            Image(systemName: module.systemImage)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(module.name)
                    if isEnabled, !required.isEmpty {
                        ReadinessTag(isWaiting: activation.isWaitingForPermission(module))
                    }
                }
                if !required.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(required) { permission in
                            PermissionBadge(permission: permission, activation: activation)
                        }
                    }
                }
            }
            Spacer()
            MoveButtons(module: module, rank: rank, count: count, settings: settings)
            Toggle(
                module.name,
                isOn: Binding(get: { isEnabled }, set: { activation.setEnabled($0, for: module) })
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .accessibilityLabel("Włącz moduł \(module.name)")
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Przenieś na górę") { settings.moveModule(module.id, by: -count) }.disabled(rank == 1)
            Button("Przenieś wyżej") { settings.moveModule(module.id, by: -1) }.disabled(rank == 1)
            Button("Przenieś niżej") { settings.moveModule(module.id, by: 1) }.disabled(rank == count)
            Button("Przenieś na dół") { settings.moveModule(module.id, by: count) }.disabled(rank == count)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Przenieś wyżej") { settings.moveModule(module.id, by: -1) }
        .accessibilityAction(named: "Przenieś niżej") { settings.moveModule(module.id, by: 1) }
    }
}

/// Strzałki zmiany kolejności: zwykłe przyciski, więc działają z klawiatury (Tab + spacja)
/// i VoiceOver, a nie tylko przeciąganiem.
private struct MoveButtons: View {
    let module: SettingsStore.ModuleDescriptor
    let rank: Int
    let count: Int
    let settings: SettingsStore

    var body: some View {
        HStack(spacing: 2) {
            Button { settings.moveModule(module.id, by: -1) } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(rank == 1)
            .help("Przenieś \(module.name) wyżej")
            .accessibilityLabel("Przenieś \(module.name) wyżej")
            Button { settings.moveModule(module.id, by: 1) } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(rank == count)
            .help("Przenieś \(module.name) niżej")
            .accessibilityLabel("Przenieś \(module.name) niżej")
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
    }
}

/// Czy włączony moduł może działać: „Gotowy” albo „Czeka na zgodę”.
private struct ReadinessTag: View {
    let isWaiting: Bool

    var body: some View {
        Text(isWaiting ? "Czeka na zgodę" : "Gotowy")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isWaiting ? .orange : .green)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background((isWaiting ? Color.orange : Color.green).opacity(0.15), in: Capsule())
    }
}

/// Stan uprawnienia zwykłymi słowami, z akcją, gdy coś trzeba zrobić.
private struct PermissionBadge: View {
    let permission: AppPermission
    let activation: ModuleActivation
    @State private var isRequesting = false

    private var status: PermissionStatus { activation.permissions.status(of: permission) }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text("\(permission.title): \(description)")
            switch status {
            case .notDetermined:
                Button("Zezwól") {
                    isRequesting = true
                    Task {
                        await activation.permissions.request(permission)
                        isRequesting = false
                    }
                }
                .buttonStyle(.link)
                .foregroundStyle(Color.accentColor)
                .disabled(isRequesting)
            case .denied:
                Button("Otwórz Ustawienia systemowe") { NSWorkspace.shared.open(permission.settingsURL) }
                    .buttonStyle(.link)
                    .foregroundStyle(Color.accentColor)
            default:
                EmptyView()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var description: String {
        switch status {
        case .granted: "dostęp przyznany"
        case .denied: "brak dostępu"
        case .notDetermined: "jeszcze nie zapytano"
        case .unknown: "sprawdzane przy pierwszym użyciu"
        case .unavailable: "niedostępne w tej wersji"
        }
    }

    private var icon: String {
        switch status {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.circle.fill"
        case .notDetermined: "exclamationmark.circle"
        case .unknown: "clock"
        case .unavailable: "minus.circle"
        }
    }

    private var color: Color {
        switch status {
        case .granted: .green
        case .denied: .red
        case .notDetermined: .orange
        case .unknown, .unavailable: .secondary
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
