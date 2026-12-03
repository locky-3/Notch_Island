import Foundation
import Observation

/// Ustawienia aplikacji zapisywane w `UserDefaults`. Jedyne źródło ustawień dla modułów
/// i wyspy: moduły nie czytają `UserDefaults` same.
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    /// Moduł widoczny w ustawieniach (rejestruje go `IslandViewModel`).
    struct ModuleDescriptor: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let systemImage: String
    }

    enum Key {
        static let hoverDelay = "hoverDelayMilliseconds"
        static let showOnScreensWithoutNotch = "showOnScreensWithoutNotch"
        static let launchAtLogin = "launchAtLogin"
        static let moduleOrder = "moduleOrder"
        static let disabledModules = "disabledModules"
        static let nowPlayingSourceMode = NowPlayingSourceMode.defaultsKey
    }

    static let hoverDelayRange = 0...600

    @ObservationIgnored private let defaults: UserDefaults

    // MARK: Ogólne

    /// Opóźnienie rozwinięcia wyspy po najechaniu kursorem.
    var hoverDelayMilliseconds: Int {
        didSet { defaults.set(hoverDelayMilliseconds, forKey: Key.hoverDelay) }
    }

    /// Opóźnienie przycięte do `hoverDelayRange`.
    var hoverDelay: Duration {
        .milliseconds(min(max(hoverDelayMilliseconds, Self.hoverDelayRange.lowerBound), Self.hoverDelayRange.upperBound))
    }

    /// Pokazuj pigułkę na ekranie bez notcha (np. na zewnętrznym monitorze).
    var showOnScreensWithoutNotch: Bool {
        didSet { defaults.set(showOnScreensWithoutNotch, forKey: Key.showOnScreensWithoutNotch) }
    }

    /// Start przy logowaniu. Na razie tylko zapamiętywany; działanie dodaje zadanie 3.4.
    var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Key.launchAtLogin) }
    }

    // MARK: Muzyka

    var nowPlayingSourceMode: NowPlayingSourceMode {
        didSet { defaults.set(nowPlayingSourceMode.rawValue, forKey: Key.nowPlayingSourceMode) }
    }

    // MARK: Moduły

    /// Zarejestrowane moduły w kolejności z ustawień (pierwszy = najwyższy priorytet).
    private(set) var modules: [ModuleDescriptor] = []
    /// Zapamiętana kolejność identyfikatorów; może zawierać moduły, których już nie ma.
    private(set) var moduleOrder: [String] {
        didSet { defaults.set(moduleOrder, forKey: Key.moduleOrder) }
    }
    private(set) var disabledModuleIDs: Set<String> {
        didSet { defaults.set(disabledModuleIDs.sorted(), forKey: Key.disabledModules) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hoverDelayMilliseconds = defaults.object(forKey: Key.hoverDelay) as? Int ?? 150
        showOnScreensWithoutNotch = defaults.object(forKey: Key.showOnScreensWithoutNotch) as? Bool ?? true
        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        nowPlayingSourceMode = NowPlayingSourceMode.current(in: defaults)
        moduleOrder = defaults.stringArray(forKey: Key.moduleOrder) ?? []
        disabledModuleIDs = Set(defaults.stringArray(forKey: Key.disabledModules) ?? [])
    }

    /// Ustawia listę dostępnych modułów. Nowe (spoza zapisanej kolejności) trafiają na koniec,
    /// w kolejności rejestracji.
    func registerModules(_ descriptors: [ModuleDescriptor]) {
        let known = Set(moduleOrder)
        let added = descriptors.map(\.id).filter { !known.contains($0) }
        if !added.isEmpty { moduleOrder += added }
        let rank = Dictionary(moduleOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        modules = descriptors.sorted { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
    }

    func isModuleEnabled(_ id: String) -> Bool {
        !disabledModuleIDs.contains(id)
    }

    func setModule(_ id: String, enabled: Bool) {
        if enabled {
            disabledModuleIDs.remove(id)
        } else {
            disabledModuleIDs.insert(id)
        }
    }

    /// Priorytet modułu z kolejności: wyżej na liście = większa liczba. Nieznany moduł: 0.
    func modulePriority(_ id: String) -> Int {
        guard let index = modules.firstIndex(where: { $0.id == id }) else { return 0 }
        return modules.count - index
    }

    /// Przeciąganie na liście modułów (`onMove`).
    func moveModules(fromOffsets source: IndexSet, toOffset destination: Int) {
        var reordered = modules
        reordered.move(fromOffsets: source, toOffset: destination)
        modules = reordered
        // Moduły nieobecne teraz zachowują swoje miejsce na końcu zapisanej kolejności.
        let visible = Set(reordered.map(\.id))
        moduleOrder = reordered.map(\.id) + moduleOrder.filter { !visible.contains($0) }
    }
}
