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
        var permissions: [AppPermission] = []
        var isEnabledByDefault = true
    }

    enum Key {
        static let hoverDelay = "hoverDelayMilliseconds"
        static let showOnScreensWithoutNotch = "showOnScreensWithoutNotch"
        static let hideInFullScreen = "hideInFullScreen"
        static let moduleOrder = "moduleOrder"
        static let disabledModules = "disabledModules"
        static let weatherCity = "weatherCity"
        static let disabledEventKinds = "disabledEventKinds"
        static let timerFocusMinutes = "timerFocusMinutes"
        static let timerShortBreakMinutes = "timerShortBreakMinutes"
        static let timerLongBreakMinutes = "timerLongBreakMinutes"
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

    /// Chowaj wyspę, gdy aplikacja jest na pełnym ekranie (film, prezentacja). Głośność
    /// i jasność pokazują się wtedy dalej.
    var hideInFullScreen: Bool {
        didSet { defaults.set(hideInFullScreen, forKey: Key.hideInFullScreen) }
    }

    // MARK: Muzyka

    var nowPlayingSourceMode: NowPlayingSourceMode {
        didSet { defaults.set(nowPlayingSourceMode.rawValue, forKey: Key.nowPlayingSourceMode) }
    }

    var weatherCity: String {
        didSet { defaults.set(weatherCity, forKey: Key.weatherCity) }
    }

    // MARK: Zdarzenia

    /// Rodzaje zdarzeń systemowych, których wyspa nie pokazuje.
    private(set) var disabledEventKinds: Set<SystemEventKind> {
        didSet { defaults.set(disabledEventKinds.map(\.rawValue).sorted(), forKey: Key.disabledEventKinds) }
    }

    func isEventKindEnabled(_ kind: SystemEventKind) -> Bool { !disabledEventKinds.contains(kind) }

    func setEventKind(_ kind: SystemEventKind, enabled: Bool) {
        if enabled { disabledEventKinds.remove(kind) } else { disabledEventKinds.insert(kind) }
    }

    // MARK: Minutnik

    var timerFocusMinutes: Int {
        didSet { defaults.set(timerFocusMinutes, forKey: Key.timerFocusMinutes) }
    }
    var timerShortBreakMinutes: Int {
        didSet { defaults.set(timerShortBreakMinutes, forKey: Key.timerShortBreakMinutes) }
    }
    var timerLongBreakMinutes: Int {
        didSet { defaults.set(timerLongBreakMinutes, forKey: Key.timerLongBreakMinutes) }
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
        hideInFullScreen = defaults.object(forKey: Key.hideInFullScreen) as? Bool ?? true
        nowPlayingSourceMode = NowPlayingSourceMode.current(in: defaults)
        weatherCity = defaults.string(forKey: Key.weatherCity) ?? ""
        disabledEventKinds = Set((defaults.stringArray(forKey: Key.disabledEventKinds) ?? []).compactMap(SystemEventKind.init(rawValue:)))
        timerFocusMinutes = defaults.object(forKey: Key.timerFocusMinutes) as? Int ?? 25
        timerShortBreakMinutes = defaults.object(forKey: Key.timerShortBreakMinutes) as? Int ?? 5
        timerLongBreakMinutes = defaults.object(forKey: Key.timerLongBreakMinutes) as? Int ?? 15
        moduleOrder = defaults.stringArray(forKey: Key.moduleOrder) ?? []
        disabledModuleIDs = Set(defaults.stringArray(forKey: Key.disabledModules) ?? [])
    }

    /// Ustawia listę dostępnych modułów. Nowe (spoza zapisanej kolejności) trafiają na koniec,
    /// w kolejności rejestracji; nowe moduły wymagające uprawnień startują wyłączone.
    func registerModules(_ descriptors: [ModuleDescriptor]) {
        let known = Set(moduleOrder)
        let added = descriptors.filter { !known.contains($0.id) }
        if !added.isEmpty {
            moduleOrder += added.map(\.id)
            let disabledByDefault = added.filter { !$0.isEnabledByDefault }.map(\.id)
            if !disabledByDefault.isEmpty { disabledModuleIDs.formUnion(disabledByDefault) }
        }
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

    /// Przesuwa moduł o `offset` pozycji (ujemny = wyżej). Przyciski i menu na liście modułów,
    /// także z klawiatury. Poza zakresem: zostaje na brzegu.
    func moveModule(_ id: String, by offset: Int) {
        guard let index = modules.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(index + offset, 0), modules.count - 1)
        guard target != index else { return }
        moveModules(fromOffsets: IndexSet(integer: index), toOffset: target > index ? target + 1 : target)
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
