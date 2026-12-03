import AppKit
import SwiftUI

/// Okno wyjaśniające, po co NotchIsland potrzebuje Dostępności, z przyciskiem
/// do właściwego miejsca w Ustawieniach systemowych. Samo się zamyka po nadaniu zgody.
@MainActor
final class AccessibilityOnboardingWindow: AccessibilityOnboardingPresenting {
    private let permission: SystemAccessibilityPermission
    private var window: NSWindow?

    init(permission: SystemAccessibilityPermission) {
        self.permission = permission
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: .zero,
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "NotchIsland — Dostępność"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: AccessibilityOnboardingView(
                permission: permission,
                dismiss: { [weak self] in self?.close() }
            ))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }
}

private struct AccessibilityOnboardingView: View {
    let permission: SystemAccessibilityPermission
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                Text("Głośność i jasność na wyspie")
                    .font(.title2.bold())
            }

            Text("Żeby zastąpić systemowe okienko głośności i jasności, NotchIsland musi odbierać naciśnięcia tych klawiszy. macOS pozwala na to tylko aplikacjom z uprawnieniem **Dostępność**. Inne klawisze nie są czytane.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Label("Kliknij „Otwórz Ustawienia systemowe”.", systemImage: "1.circle")
                Label("Włącz przełącznik przy NotchIsland. Jeśli go nie ma, kliknij „Pokaż w Finderze” i przeciągnij aplikację na listę.", systemImage: "2.circle")
                Label("Wróć tutaj — restart nie jest potrzebny.", systemImage: "3.circle")
            }
            .fixedSize(horizontal: false, vertical: true)

            Text("Przełącznik jest włączony, a okno dalej czeka? Po aktualizacji macOS traktuje NotchIsland jak nową aplikację. Zaznacz ją na liście, usuń przyciskiem „−” i przeciągnij ponownie z Findera.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                if permission.isTrusted {
                    Label("Uprawnienie nadane", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    ProgressView().controlSize(.small)
                    Text("Czekam na zgodę…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Nie teraz", action: dismiss)
                Button("Pokaż w Finderze") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                .disabled(permission.isTrusted)
                Button("Otwórz Ustawienia systemowe") {
                    permission.requestAccess()
                    permission.openSystemSettings()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(permission.isTrusted)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

#Preview {
    AccessibilityOnboardingView(permission: SystemAccessibilityPermission(), dismiss: {})
}
