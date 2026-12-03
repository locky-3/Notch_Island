import SwiftUI

/// Moduł-atrapa do ręcznego testowania wyspy i do testów kolejki. Rejestrowany tylko w DEBUG.
///
/// Po starcie zgłasza ciągłą aktywność o niskim priorytecie (wyspa przechodzi w compact).
/// Z widoku expanded można wywołać krótki alert o wysokim priorytecie.
@MainActor
@Observable
final class DemoModule: IslandModule {
    static let idleKey = "idle"
    static let alertKey = "alert"

    let id = "demo"
    let name = "Demo"
    let systemImage = "sparkles"
    var priority = 0
    var isEnabled = true

    private(set) var showsIdleActivity = false
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "demo")

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    func start() {
        setShowsIdleActivity(true)
    }

    func stop() {
        showsIdleActivity = false
        activities.endAll()
    }

    func setShowsIdleActivity(_ shows: Bool) {
        showsIdleActivity = shows
        if shows {
            activities.show(Self.idleKey, priority: .low, lifetime: .continuous)
        } else {
            activities.end(Self.idleKey)
        }
    }

    func triggerAlert(for duration: Duration = .seconds(3)) {
        activities.show(Self.alertKey, priority: .high, lifetime: .timed(duration))
    }

    func compactLeading(for activity: Activity) -> some View {
        Image(systemName: activity.key == Self.alertKey ? "bell.fill" : "sparkles")
            .foregroundStyle(activity.key == Self.alertKey ? .orange : .white)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Text(activity.key == Self.alertKey ? "alert" : "demo")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white.opacity(0.8))
    }

    func expandedView() -> some View {
        DemoExpandedView(module: self)
    }
}

private struct DemoExpandedView: View {
    let module: DemoModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Moduł demonstracyjny")
                .font(.headline)
            HStack(spacing: 12) {
                Button("Alert na 3 s") { module.triggerAlert() }
                Toggle(
                    "Aktywność ciągła",
                    isOn: Binding(get: { module.showsIdleActivity }, set: { module.setShowsIdleActivity($0) })
                )
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview {
    DemoModule().expandedView()
        .padding()
        .frame(width: 460, height: 150)
        .background(.black)
}
