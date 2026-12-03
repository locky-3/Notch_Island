import Foundation

/// Priorytet aktywności. Wygrywa wyższy (docs/PLAN.md → „Priorytety aktywności”).
enum ActivityPriority: Int, Comparable, Sendable, CaseIterable {
    /// Trwający timer, licznik półki.
    case low
    /// Muzyka, spotkanie za ≤ 10 min.
    case medium
    /// Koniec timera, ładowarka, niski stan baterii, alert CPU.
    case high
    /// HUD głośności i jasności.
    case highest

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Jak długo aktywność jest widoczna.
enum ActivityLifetime: Sendable, Equatable {
    /// Do jawnego zakończenia (`ActivityUpdate.end`).
    case continuous
    /// Znika sama po podanym czasie. Ponowne zgłoszenie liczy czas od nowa.
    case timed(Duration)
}

/// Coś, co moduł chce pokazać obok notcha.
struct Activity: Identifiable, Sendable, Equatable {
    struct ID: Hashable, Sendable {
        let moduleID: String
        let key: String
    }

    let moduleID: String
    /// Klucz w obrębie modułu, np. `"playing"` albo `"trackChanged"`.
    let key: String
    var priority: ActivityPriority
    var lifetime: ActivityLifetime

    var id: ID { ID(moduleID: moduleID, key: key) }
}

/// Zdarzenie w strumieniu aktywności modułu.
enum ActivityUpdate: Sendable, Equatable {
    /// Pokaż aktywność albo zaktualizuj tę o tym samym kluczu.
    case show(Activity)
    /// Zakończ aktywność o danym kluczu.
    case end(key: String)
    /// Zakończ wszystkie aktywności modułu.
    case endAll
}

extension Duration {
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
