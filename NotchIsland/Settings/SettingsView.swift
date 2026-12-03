import SwiftUI

/// Tymczasowe okno ustawień. Pełne ustawienia (zakładki, SettingsStore) — zadanie 2.6.
struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("Wersja") {
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }
            Text("Ustawienia pojawią się w kolejnej wersji.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 200)
    }
}

#Preview {
    SettingsView()
}
