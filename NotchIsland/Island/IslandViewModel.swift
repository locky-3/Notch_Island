import AppKit
import Observation
import SwiftUI

enum IslandState: Sendable, Equatable {
    /// Czarny kształt notcha, nic się nie dzieje.
    case collapsed
    /// Notch poszerzony na boki, obok niego widoki aktywności.
    case compact
    /// Wyspa rozwinięta po najechaniu kursorem.
    case expanded
}

/// Stan wyspy: rozmiar notcha, hover, moduły i aktywność widoczna obok notcha.
/// Zmienia go tylko Claude Code — zob. CLAUDE.md.
@MainActor
@Observable
final class IslandViewModel {
    /// Sprężyna z lekkim odbiciem, jak Dynamic Island.
    /// Z „Ogranicz ruch” w macOS: zwykłe, krótkie przejście bez sprężyny.
    static var animation: Animation {
        reduceMotion ? reducedAnimation : .spring(response: 0.42, dampingFraction: 0.74)
    }
    /// Zwijanie bez odbicia: sprężyna z odbiciem na chwilę zwężała wyspę bardziej niż notch,
    /// a wtedy obok sprzętowego wycięcia było widać jego krawędź.
    static var shrinkAnimation: Animation {
        reduceMotion ? reducedAnimation : .spring(response: 0.34, dampingFraction: 1.0)
    }
    private static let reducedAnimation = Animation.easeInOut(duration: 0.2)
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Włączenie i kolejność modułów, opóźnienie hovera.
    let settings: SettingsStore
    @ObservationIgnored private let now: @MainActor () -> Date

    private(set) var notchSize = NotchGeometry.virtualPillSize
    private(set) var hasNotch = false
    private(set) var isExpanded = false
    /// Użytkownik przeciąga plik w pobliżu notcha: wyspa jest strefą upuszczania.
    private(set) var isFileDragNear = false
    /// Przeciągany plik jest nad wyspą (podświetlenie).
    var isDropTargeted = false
    /// Aktywność o najwyższym priorytecie; `nil` = nic do pokazania.
    private(set) var currentActivity: Activity?
    private(set) var modules: [any IslandModule] = []
    /// Moduł pokazany w stanie expanded: bieżącej aktywności albo ostatnio aktywny.
    private(set) var selectedModuleID: String?
    /// Moduł ostatniej aktywności; hover po jej zakończeniu nadal pokazuje ten moduł.
    private(set) var lastActiveModuleID: String?

    @ObservationIgnored private var queue = ActivityQueue()
    @ObservationIgnored private var runningModuleIDs: Set<String> = []
    @ObservationIgnored private var subscriptions: [Task<Void, Never>] = []
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var isHovering = false
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    @ObservationIgnored private var isObservingSettings = false

    init(settings: SettingsStore = .shared, now: @escaping @MainActor () -> Date = Date.init) {
        self.settings = settings
        self.now = now
    }

    var state: IslandState {
        if isExpanded || isFileDragNear || isPresentingAlert { return .expanded }
        if currentActivity != nil { return .compact }
        return .collapsed
    }

    // MARK: Moduły

    /// Włączone moduły w kolejności z ustawień (od najważniejszego).
    var enabledModules: [any IslandModule] {
        modules
            .filter { settings.isModuleEnabled($0.id) }
            .sorted { settings.modulePriority($0.id) > settings.modulePriority($1.id) }
    }

    /// Moduł, który zgłosił bieżącą aktywność.
    var currentModule: (any IslandModule)? {
        guard let currentActivity else { return nil }
        return module(withID: currentActivity.moduleID)
    }

    var selectedModule: (any IslandModule)? {
        // Alert rozwinięty bez najechania pokazuje moduł, który go zgłosił.
        if isPresentingAlert, !isExpanded, !isFileDragNear { return currentModule }
        return selectedModuleID.flatMap(module(withID:))
    }

    /// Bieżąca aktywność to krótki alert pokazywany od razu jako rozwinięta karta.
    var isPresentingAlert: Bool { presentsExpanded(currentActivity) }

    private func presentsExpanded(_ activity: Activity?) -> Bool {
        guard let activity, let module = module(withID: activity.moduleID) else { return false }
        return module.presentsExpanded(activity)
    }

    /// Moduł, który pokazałaby rozwinięta wyspa; `nil` = nic nie jest używane, więc hover
    /// nie rozwija wyspy.
    var moduleToExpand: (any IslandModule)? {
        if let currentModule { return currentModule }
        guard let lastActiveModuleID, runningModuleIDs.contains(lastActiveModuleID) else { return nil }
        return module(withID: lastActiveModuleID)
    }

    /// Szerokość pól obok notcha dla bieżącej aktywności.
    var compactSideWidth: CGFloat {
        guard let currentActivity, let currentModule else { return IslandMetrics.compactSideWidth }
        return currentModule.compactWidth(for: currentActivity)
    }

    private func compactWidth(of activity: Activity?) -> CGFloat {
        guard let activity, let module = module(withID: activity.moduleID) else { return IslandMetrics.compactSideWidth }
        return module.compactWidth(for: activity)
    }

    /// Moduł przyjmujący upuszczane pliki (pierwszy włączony).
    var dropTarget: (any IslandFileDropTarget)? {
        enabledModules.lazy.compactMap { $0 as? any IslandFileDropTarget }.first
    }

    func module(withID id: String) -> (any IslandModule)? {
        modules.first { $0.id == id }
    }

    /// Podłącza moduły: czyta ich strumienie aktywności i uruchamia włączone.
    func setModules(_ newModules: [any IslandModule]) {
        stopModules()
        modules = newModules
        settings.registerModules(newModules.map {
            SettingsStore.ModuleDescriptor(
                id: $0.id, name: $0.name, systemImage: $0.systemImage,
                permissions: $0.permissions, isEnabledByDefault: $0.isEnabledByDefault
            )
        })
        observeSettings()
        for module in newModules {
            let moduleID = module.id
            let updates = module.activityUpdates
            subscriptions.append(Task { [weak self] in
                for await update in updates {
                    self?.apply(update, from: moduleID)
                }
            })
        }
        refreshEnabledModules()
    }

    /// Uruchamia moduły, które zostały włączone, i zatrzymuje wyłączone.
    /// Wołane samo po zmianie w `SettingsStore`.
    func refreshEnabledModules() {
        for module in modules {
            let isRunning = runningModuleIDs.contains(module.id)
            let isEnabled = settings.isModuleEnabled(module.id)
            if isEnabled, !isRunning {
                runningModuleIDs.insert(module.id)
                module.start()
            } else if !isEnabled, isRunning {
                runningModuleIDs.remove(module.id)
                module.stop()
                queue.endAll(moduleID: module.id)
            }
        }
        recompute()
    }

    /// Reaguje na włączenie, wyłączenie i zmianę kolejności modułów w ustawieniach.
    private func observeSettings() {
        guard !isObservingSettings else { return }
        isObservingSettings = true
        withObservationTracking {
            _ = settings.disabledModuleIDs
            _ = settings.modules
        } onChange: { [weak self] in
            // onChange przychodzi przed zapisem nowej wartości: czytamy ją w kolejnym kroku.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isObservingSettings = false
                self.refreshEnabledModules()
                if !self.modules.isEmpty { self.observeSettings() }
            }
        }
    }

    /// Zatrzymuje wszystkie moduły i przestaje czytać ich strumienie.
    func stopModules() {
        for module in modules where runningModuleIDs.contains(module.id) {
            module.stop()
        }
        runningModuleIDs.removeAll()
        subscriptions.forEach { $0.cancel() }
        subscriptions.removeAll()
        expiryTask?.cancel()
        expiryTask = nil
        queue = ActivityQueue()
        modules = []
        recompute()
    }

    // MARK: Aktywności

    func apply(_ update: ActivityUpdate, from moduleID: String) {
        // Aktywności wyłączonych modułów nie trafiają na wyspę.
        guard runningModuleIDs.contains(moduleID) else { return }
        queue.apply(update, moduleID: moduleID, now: now())
        recompute()
    }

    private func recompute() {
        let date = now()
        queue.removeExpired(now: date)
        let next = queue.current(now: date) { settings.modulePriority($0) }
        if next != currentActivity {
            let shrinks = next == nil
                || (isPresentingAlert && !presentsExpanded(next))
                || (currentActivity != nil && compactWidth(of: next) < compactSideWidth)
            withAnimation(shrinks ? Self.shrinkAnimation : Self.animation) { currentActivity = next }
        }
        // Tylko trwające aktywności (muzyka, minutnik, półka) zostają „ostatnio używanym” modułem;
        // krótkie zdarzenia i alerty po zniknięciu nie wracają przy najechaniu.
        if let next, next.lifetime == .continuous { lastActiveModuleID = next.moduleID }
        scheduleExpiry()
    }

    /// Jeden timer do najbliższego wygaśnięcia; brak aktywności czasowych = brak timera.
    private func scheduleExpiry() {
        expiryTask?.cancel()
        expiryTask = nil
        guard let expiry = queue.nextExpiry else { return }
        let delay = max(0, expiry.timeIntervalSince(now()))
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.recompute()
        }
    }

    // MARK: Geometria

    /// Zmierzona szerokość treści compact w pigułce (ekran bez notcha) dla danej aktywności.
    private(set) var pillContent: (activity: Activity.ID, width: CGFloat)?

    /// Widok podaje szerokość treści, a pigułka dopasowuje się do niej (bez pustego miejsca
    /// na notch, którego nie ma).
    func setPillContentWidth(_ width: CGFloat, for activity: Activity.ID) {
        guard !hasNotch, activity == currentActivity?.id else { return }
        if let pillContent, pillContent.activity == activity, abs(pillContent.width - width) < 0.5 { return }
        withAnimation(Self.animation) { pillContent = (activity, width) }
    }

    /// Szerokość pigułki compact: zmierzona treść, a zanim ją zmierzymy, szacunek z pól modułu.
    private var pillCompactWidth: CGFloat {
        let measured = pillContent.flatMap { $0.activity == currentActivity?.id ? $0.width : nil }
        let width = measured ?? 2 * compactSideWidth + IslandMetrics.pillContentSpacing
        return max(notchSize.width, ceil(width))
    }

    func updateGeometry(_ geometry: NotchGeometry) {
        notchSize = geometry.notchRect.size
        hasNotch = geometry.hasNotch
    }

    /// Uszy tylko, gdy wyspa wychodzi poza notch. Zwinięta nie rysuje nic obok sprzętowego
    /// wycięcia (inaczej widać czarną obwódkę, po której poznać, że to nie notch).
    var topCornerRadius: CGFloat { hasNotch && state != .collapsed ? IslandMetrics.notchEarRadius : 0 }

    var bottomCornerRadius: CGFloat {
        switch state {
        case .expanded: IslandMetrics.expandedBottomRadius
        case .collapsed, .compact: hasNotch ? IslandMetrics.notchBottomRadius : notchSize.height / 2
        }
    }

    /// Rozmiar ciała wyspy (bez uszu).
    var bodySize: CGSize {
        switch state {
        case .collapsed:
            // Na ekranie z notchem lekko mniejsza niż wycięcie: prostokąt z pasków menu bywa
            // o włos szerszy od fizycznego notcha, a zwinięta wyspa ma być całkiem za nim.
            hasNotch
                ? CGSize(width: notchSize.width - 2 * IslandMetrics.collapsedInset, height: notchSize.height - IslandMetrics.collapsedInset)
                : notchSize
        case .compact:
            hasNotch
                ? CGSize(width: notchSize.width + 2 * compactSideWidth, height: notchSize.height)
                : CGSize(width: pillCompactWidth, height: notchSize.height)
        case .expanded:
            expandedBodySize(for: isFileDragNear ? dropTarget.flatMap { module(withID: $0.id) } : selectedModule)
        }
    }

    /// Rozwinięta wyspa w rozmiarze treści modułu, ale nie węższa niż notch z polami compact.
    private func expandedBodySize(for module: (any IslandModule)?) -> CGSize {
        let content = module?.expandedSize
            ?? CGSize(width: IslandMetrics.expandedMinWidth, height: IslandMetrics.expandedContentHeight)
        return CGSize(
            width: max(content.width, notchSize.width + 2 * IslandMetrics.compactSideWidth),
            height: notchSize.height + content.height
        )
    }

    /// Rozmiar kształtu po rozwinięciu na module przyjmującym pliki (strefa upuszczania).
    var expandedShapeSize: CGSize {
        let body = expandedBodySize(for: dropTarget.flatMap { module(withID: $0.id) })
        return CGSize(width: body.width + 2 * topCornerRadius, height: body.height)
    }

    /// Rozmiar całego kształtu razem z uszami; ten obszar przechwytuje kursor.
    var shapeSize: CGSize {
        let body = bodySize
        return CGSize(width: body.width + 2 * topCornerRadius, height: body.height)
    }

    // MARK: Przeciąganie plików

    /// Przeciągany plik zbliżył się do notcha albo się oddalił. Wyspa rozwija się na module
    /// przyjmującym pliki; bez takiego modułu nic się nie dzieje.
    func setFileDragNear(_ near: Bool) {
        if near {
            guard !isFileDragNear, let target = dropTarget else { return }
            selectedModuleID = target.id
            withAnimation(Self.animation) { isFileDragNear = true }
        } else {
            guard isFileDragNear else { return }
            isDropTargeted = false
            withAnimation(Self.shrinkAnimation) { isFileDragNear = false }
        }
    }

    /// Upuszczenie na wyspę. `false`, gdy nie ma modułu przyjmującego pliki albo nic nie przyjął.
    func acceptDrop(from pasteboard: NSPasteboard) -> Bool {
        isDropTargeted = false
        guard let target = dropTarget else { return false }
        selectedModuleID = target.id
        return target.acceptDrop(from: pasteboard)
    }

    // MARK: Hover

    /// Kursor wszedł nad wyspę albo z niej zjechał. Rozwinięcie następuje po `hoverDelay`,
    /// zwinięcie od razu.
    func setHovering(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        isHovering = hovering
        hoverTask?.cancel()
        hoverTask = nil

        if hovering {
            hoverTask = Task { [weak self, hoverDelay = settings.hoverDelay] in
                try? await Task.sleep(for: hoverDelay)
                guard let self, !Task.isCancelled, self.isHovering else { return }
                self.setExpanded(true)
            }
        } else {
            setExpanded(false)
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        if expanded {
            // Tylko to, co jest używane: bez aktywności (bieżącej albo ostatniej) nie rozwijamy.
            guard let module = moduleToExpand else { return }
            selectedModuleID = module.id
        }
        withAnimation(expanded ? Self.animation : Self.shrinkAnimation) { isExpanded = expanded }
    }
}
