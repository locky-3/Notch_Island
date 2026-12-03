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
    static let animation = Animation.spring(response: 0.4, dampingFraction: 0.8)

    /// Opóźnienie rozwinięcia po najechaniu kursorem.
    @ObservationIgnored var hoverDelay: Duration
    @ObservationIgnored private let now: @MainActor () -> Date

    private(set) var notchSize = NotchGeometry.virtualPillSize
    private(set) var hasNotch = false
    private(set) var isExpanded = false
    /// Aktywność o najwyższym priorytecie; `nil` = nic do pokazania.
    private(set) var currentActivity: Activity?
    private(set) var modules: [any IslandModule] = []
    /// Moduł pokazany w stanie expanded.
    var selectedModuleID: String?

    @ObservationIgnored private var queue = ActivityQueue()
    @ObservationIgnored private var runningModuleIDs: Set<String> = []
    @ObservationIgnored private var subscriptions: [Task<Void, Never>] = []
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var isHovering = false
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    init(hoverDelay: Duration = .milliseconds(150), now: @escaping @MainActor () -> Date = Date.init) {
        self.hoverDelay = hoverDelay
        self.now = now
    }

    var state: IslandState {
        if isExpanded { return .expanded }
        if currentActivity != nil { return .compact }
        return .collapsed
    }

    // MARK: Moduły

    /// Włączone moduły, od najważniejszego.
    var enabledModules: [any IslandModule] {
        modules.filter(\.isEnabled).sorted { $0.priority > $1.priority }
    }

    /// Moduł, który zgłosił bieżącą aktywność.
    var currentModule: (any IslandModule)? {
        guard let currentActivity else { return nil }
        return module(withID: currentActivity.moduleID)
    }

    var selectedModule: (any IslandModule)? {
        selectedModuleID.flatMap(module(withID:)) ?? enabledModules.first
    }

    func module(withID id: String) -> (any IslandModule)? {
        modules.first { $0.id == id }
    }

    /// Podłącza moduły: czyta ich strumienie aktywności i uruchamia włączone.
    func setModules(_ newModules: [any IslandModule]) {
        stopModules()
        modules = newModules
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

    /// Uruchamia moduły, które zostały włączone, i zatrzymuje wyłączone
    /// (np. po zmianie w ustawieniach).
    func refreshEnabledModules() {
        for module in modules {
            let isRunning = runningModuleIDs.contains(module.id)
            if module.isEnabled, !isRunning {
                runningModuleIDs.insert(module.id)
                module.start()
            } else if !module.isEnabled, isRunning {
                runningModuleIDs.remove(module.id)
                module.stop()
                queue.endAll(moduleID: module.id)
            }
        }
        recompute()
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
        let priorities = Dictionary(modules.map { ($0.id, $0.priority) }, uniquingKeysWith: { first, _ in first })
        let next = queue.current(now: date) { priorities[$0] ?? 0 }
        if next != currentActivity {
            withAnimation(Self.animation) { currentActivity = next }
        }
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

    func updateGeometry(_ geometry: NotchGeometry) {
        notchSize = geometry.notchRect.size
        hasNotch = geometry.hasNotch
    }

    var topCornerRadius: CGFloat { hasNotch ? IslandMetrics.notchEarRadius : 0 }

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
            notchSize
        case .compact:
            CGSize(width: notchSize.width + 2 * IslandMetrics.compactSideWidth, height: notchSize.height)
        case .expanded:
            CGSize(
                width: max(IslandMetrics.expandedMinWidth, notchSize.width + 2 * IslandMetrics.compactSideWidth),
                height: notchSize.height + IslandMetrics.expandedContentHeight
            )
        }
    }

    /// Rozmiar całego kształtu razem z uszami; ten obszar przechwytuje kursor.
    var shapeSize: CGSize {
        let body = bodySize
        return CGSize(width: body.width + 2 * topCornerRadius, height: body.height)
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
            hoverTask = Task { [weak self, hoverDelay] in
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
            // Rozwinięta wyspa pokazuje moduł bieżącej aktywności, jeśli jest.
            selectedModuleID = currentActivity?.moduleID ?? selectedModuleID ?? enabledModules.first?.id
        }
        withAnimation(Self.animation) { isExpanded = expanded }
    }
}
