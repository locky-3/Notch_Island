import SwiftUI

/// Moduł wyspy (muzyka, bateria, timer…). Zmienia go tylko Claude Code — zob. CLAUDE.md.
///
/// Moduł zgłasza aktywności przez `activityUpdates` (najprościej przez `ActivityChannel`),
/// a view model wybiera tę o najwyższym priorytecie i pokazuje jej widoki obok notcha.
/// Po najechaniu kursorem wyspa pokazuje `expandedView()`.
@MainActor
protocol IslandModule: AnyObject {
    associatedtype CompactLeading: View
    associatedtype CompactTrailing: View
    associatedtype Expanded: View

    /// Stały identyfikator, np. `"music"`. Musi być unikalny.
    var id: String { get }
    /// Nazwa widoczna dla użytkownika, np. „Muzyka”.
    var name: String { get }
    /// SF Symbol modułu (zakładki w stanie expanded, ustawienia).
    var systemImage: String { get }
    /// Priorytet modułu: rozstrzyga remis między aktywnościami o tym samym priorytecie.
    /// Wyższy wygrywa.
    var priority: Int { get }
    /// Wyłączony moduł nie jest uruchamiany i nie pojawia się na wyspie.
    var isEnabled: Bool { get }

    /// Strumień aktywności. View model czyta go przez cały czas życia modułu,
    /// więc musi to być zawsze ten sam strumień (np. `ActivityChannel.updates`).
    var activityUpdates: AsyncStream<ActivityUpdate> { get }

    /// Uruchom serwisy modułu. Wywoływane, gdy moduł jest włączony.
    /// Tu (a nie w `init`) proś o uprawnienia i startuj nasłuchiwanie.
    func start()
    /// Zatrzymaj serwisy i timery. Aktywności modułu znikają same.
    func stop()

    /// Widok na lewo od notcha (stan compact). Pole ma `IslandMetrics.compactSideWidth` pt.
    @ViewBuilder func compactLeading(for activity: Activity) -> CompactLeading
    /// Widok na prawo od notcha (stan compact).
    @ViewBuilder func compactTrailing(for activity: Activity) -> CompactTrailing
    /// Pełny widok rozwiniętej wyspy, pod notchem.
    @ViewBuilder func expandedView() -> Expanded
}

extension IslandModule {
    var systemImage: String { "square.grid.2x2" }
    var priority: Int { 0 }
    var isEnabled: Bool { true }

    func anyCompactLeading(for activity: Activity) -> AnyView { AnyView(compactLeading(for: activity)) }
    func anyCompactTrailing(for activity: Activity) -> AnyView { AnyView(compactTrailing(for: activity)) }
    func anyExpandedView() -> AnyView { AnyView(expandedView()) }
}

/// Wygodne źródło `activityUpdates` dla modułu.
///
/// ```swift
/// let activities = ActivityChannel(moduleID: "music")
/// var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }
/// activities.show("trackChanged", priority: .medium, lifetime: .timed(.seconds(2)))
/// ```
final class ActivityChannel: Sendable {
    let moduleID: String
    let updates: AsyncStream<ActivityUpdate>
    private let continuation: AsyncStream<ActivityUpdate>.Continuation

    init(moduleID: String) {
        self.moduleID = moduleID
        (updates, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    deinit {
        continuation.finish()
    }

    func show(_ key: String, priority: ActivityPriority, lifetime: ActivityLifetime) {
        continuation.yield(.show(Activity(moduleID: moduleID, key: key, priority: priority, lifetime: lifetime)))
    }

    func end(_ key: String) {
        continuation.yield(.end(key: key))
    }

    func endAll() {
        continuation.yield(.endAll)
    }
}
