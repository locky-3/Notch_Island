import SwiftUI

/// Tymczasowe okno ustawień. Pełne ustawienia (zakładki, SettingsStore) — zadanie 2.6.
struct SettingsView: View {
    @AppStorage(NowPlayingSourceMode.defaultsKey) private var nowPlayingSource = NowPlayingSourceMode.auto

    var body: some View {
        Form {
            Section("Muzyka") {
                Picker("Źródło danych", selection: $nowPlayingSource) {
                    ForEach(NowPlayingSourceMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text("Automatycznie: MediaRemote (także przeglądarki), a gdy nie działa — AppleScript dla Spotify i Muzyki.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Wersja") {
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }
            Text("Ustawienia pojawią się w kolejnej wersji.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 300)
    }
}

#Preview {
    SettingsView()
}
