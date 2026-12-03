import SwiftUI

@main
struct NotchIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("NotchIsland", systemImage: "capsule.fill") {
            MenuBarContent()
        }

        Settings {
            SettingsView(settings: .shared)
        }
    }
}

/// Zawartość menu w pasku menu. Aplikacja jest agentem (`LSUIElement`), więc przed
/// otwarciem ustawień trzeba ją aktywować, inaczej okno pojawi się pod innymi.
private struct MenuBarContent: View {
    @Environment(\.openSettings) private var openSettings

    private let timer = TimerModule.shared

    var body: some View {
        if timer.isEnabled {
            if timer.isActive {
                Button(timer.isPaused ? "Wznów minutnik" : "Wstrzymaj minutnik") { timer.togglePause() }
                Button("Zatrzymaj minutnik") { timer.cancel() }
            } else {
                Menu("Minutnik") {
                    ForEach(TimerModule.presets, id: \.self) { minutes in
                        Button("\(minutes) min") { timer.startTimer(minutes: minutes) }
                    }
                }
                Button("Pomodoro") { timer.startPomodoro() }
            }
            Divider()
        }

        Button("Ustawienia…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button("Zakończ NotchIsland") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
