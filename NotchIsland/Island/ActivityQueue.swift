import Foundation

/// Zbiór bieżących aktywności i reguła wyboru tej, którą widać obok notcha.
///
/// Kolejność: wyższy priorytet aktywności → aktywność czasowa przed ciągłą
/// (krótkie przerywają ciągłe) → wyższy priorytet modułu → nowsza.
///
/// Kolejność modułów z ustawień (`modulePriority`) rozstrzyga więc tylko remisy: działa,
/// gdy dwie aktywności mają ten sam priorytet i obie są czasowe albo obie ciągłe.
/// Nie wypycha pilniejszej aktywności innego modułu.
/// Czysta wartość z jawnie podawanym czasem, więc testy nie potrzebują zegara.
struct ActivityQueue: Sendable {
    private struct Entry: Sendable {
        var activity: Activity
        var expiresAt: Date?
        var sequence: Int
    }

    private var entries: [Activity.ID: Entry] = [:]
    private var nextSequence = 0

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }

    /// Dodaje aktywność albo zastępuje tę o tym samym `id`. Aktywność czasowa liczy czas od `now`.
    mutating func show(_ activity: Activity, now: Date) {
        let expiresAt: Date? = switch activity.lifetime {
        case .continuous: nil
        case .timed(let duration): now.addingTimeInterval(duration.timeInterval)
        }
        entries[activity.id] = Entry(activity: activity, expiresAt: expiresAt, sequence: nextSequence)
        nextSequence += 1
    }

    mutating func end(_ id: Activity.ID) {
        entries[id] = nil
    }

    mutating func endAll(moduleID: String) {
        entries = entries.filter { $0.key.moduleID != moduleID }
    }

    mutating func apply(_ update: ActivityUpdate, moduleID: String, now: Date) {
        switch update {
        case .show(let activity):
            // Moduł może zgłaszać tylko własne aktywności.
            var activity = activity
            if activity.moduleID != moduleID {
                activity = Activity(moduleID: moduleID, key: activity.key, priority: activity.priority, lifetime: activity.lifetime)
            }
            show(activity, now: now)
        case .end(let key):
            end(Activity.ID(moduleID: moduleID, key: key))
        case .endAll:
            endAll(moduleID: moduleID)
        }
    }

    /// Usuwa aktywności, których czas minął. Zwraca `true`, gdy coś usunięto.
    @discardableResult
    mutating func removeExpired(now: Date) -> Bool {
        let before = entries.count
        entries = entries.filter { entry in entry.value.expiresAt.map { $0 > now } ?? true }
        return entries.count != before
    }

    /// Najbliższa chwila, w której któraś aktywność wygaśnie.
    var nextExpiry: Date? {
        entries.values.compactMap(\.expiresAt).min()
    }

    /// Aktywności posortowane od najważniejszej, bez wygasłych.
    func ordered(now: Date, modulePriority: (String) -> Int) -> [Activity] {
        entries.values
            .filter { entry in entry.expiresAt.map { $0 > now } ?? true }
            .sorted { lhs, rhs in
                if lhs.activity.priority != rhs.activity.priority {
                    return lhs.activity.priority > rhs.activity.priority
                }
                let lhsTimed = lhs.expiresAt != nil
                let rhsTimed = rhs.expiresAt != nil
                if lhsTimed != rhsTimed { return lhsTimed }
                let lhsModule = modulePriority(lhs.activity.moduleID)
                let rhsModule = modulePriority(rhs.activity.moduleID)
                if lhsModule != rhsModule { return lhsModule > rhsModule }
                return lhs.sequence > rhs.sequence
            }
            .map(\.activity)
    }

    /// Aktywność do pokazania obok notcha.
    func current(now: Date, modulePriority: (String) -> Int) -> Activity? {
        ordered(now: now, modulePriority: modulePriority).first
    }
}
