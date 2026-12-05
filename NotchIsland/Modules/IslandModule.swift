import AppKit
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
    /// SF Symbol modułu (ustawienia).
    var systemImage: String { get }
    // Włączenie i kolejność (= priorytet przy remisie aktywności) ustawia użytkownik;
    // trzyma je `SettingsStore`, nie moduł.

    /// Uprawnienia systemowe potrzebne modułowi. Ustawienia pokazują ich stan, a przy
    /// włączaniu modułu najpierw wyjaśniają, po co są, i dopiero wtedy proszą system.
    var permissions: [AppPermission] { get }
    /// Czy moduł jest włączony przy pierwszym uruchomieniu. Domyślnie: tylko gdy nie potrzebuje
    /// uprawnień — o zgody pytamy dopiero, gdy użytkownik sam włączy moduł.
    var isEnabledByDefault: Bool { get }

    /// Strumień aktywności. View model czyta go przez cały czas życia modułu,
    /// więc musi to być zawsze ten sam strumień (np. `ActivityChannel.updates`).
    var activityUpdates: AsyncStream<ActivityUpdate> { get }

    /// Uruchom serwisy modułu. Wywoływane, gdy moduł jest włączony w ustawieniach.
    /// Tu (a nie w `init`) proś o uprawnienia i startuj nasłuchiwanie.
    func start()
    /// Zatrzymaj serwisy i timery. Aktywności modułu znikają same.
    func stop()

    /// Szerokość każdego z dwóch pól obok notcha dla tej aktywności. Domyślnie
    /// `IslandMetrics.compactSideWidth`; szersza np. dla napisu „Ładowanie”.
    func compactWidth(for activity: Activity) -> CGFloat

    /// Rozmiar treści rozwiniętej wyspy (pod notchem, z marginesami). Wyspa dopasowuje się
    /// do niego, jak Dynamic Island: krótkie zdarzenie to niska pigułka, odtwarzacz to pełna karta.
    var expandedSize: CGSize { get }

    /// Czy aktywność pokazuje się od razu jako krótka, rozwinięta karta (bez najechania),
    /// jak alerty Dynamic Island („Połączono AirPods”). Domyślnie `false`: zwykła aktywność
    /// siedzi obok notcha. Karta zwija się sama, gdy aktywność się kończy.
    func presentsExpanded(_ activity: Activity) -> Bool

    /// Widok na lewo od notcha (stan compact), w polu o szerokości `compactWidth(for:)`.
    @ViewBuilder func compactLeading(for activity: Activity) -> CompactLeading
    /// Widok na prawo od notcha (stan compact).
    @ViewBuilder func compactTrailing(for activity: Activity) -> CompactTrailing
    /// Rozwinięta wyspa: powiększona wersja bieżącej aktywności modułu, pod notchem.
    /// Pokazywana tylko, gdy moduł ma (albo przed chwilą miał) aktywność — bez zakładek.
    @ViewBuilder func expandedView() -> Expanded
}

extension IslandModule {
    var systemImage: String { "square.grid.2x2" }
    var permissions: [AppPermission] { [] }
    var isEnabledByDefault: Bool { permissions.isEmpty }
    func compactWidth(for activity: Activity) -> CGFloat { IslandMetrics.compactSideWidth }
    var expandedSize: CGSize { CGSize(width: IslandMetrics.expandedMinWidth, height: IslandMetrics.expandedContentHeight) }
    func presentsExpanded(_ activity: Activity) -> Bool { false }

    func anyCompactLeading(for activity: Activity) -> AnyView { AnyView(compactLeading(for: activity)) }
    func anyCompactTrailing(for activity: Activity) -> AnyView { AnyView(compactTrailing(for: activity)) }
    func anyExpandedView() -> AnyView { AnyView(expandedView()) }
}

/// Moduł przyjmujący pliki upuszczone na wyspę (np. Półka). Gdy użytkownik przeciąga plik
/// w pobliże notcha, wyspa rozwija się na pierwszym włączonym module z tym protokołem.
@MainActor
protocol IslandFileDropTarget: AnyObject {
    var id: String { get }
    /// Typy schowka, które moduł przyjmuje (do rozpoznania przeciągania i rejestracji okna).
    static var acceptedDragTypes: [NSPasteboard.PasteboardType] { get }
    /// Czyta upuszczone elementy. `false` = nic nie dało się przyjąć.
    func acceptDrop(from pasteboard: NSPasteboard) -> Bool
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
