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

/// Stan wyspy: rozmiar notcha, hover i to, co aktualnie pokazać.
@MainActor
@Observable
final class IslandViewModel {
    static let animation = Animation.spring(response: 0.4, dampingFraction: 0.8)

    /// Opóźnienie rozwinięcia po najechaniu kursorem.
    @ObservationIgnored var hoverDelay: Duration

    private(set) var notchSize = NotchGeometry.virtualPillSize
    private(set) var hasNotch = false
    private(set) var isExpanded = false

    @ObservationIgnored private var isHovering = false
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    init(hoverDelay: Duration = .milliseconds(150)) {
        self.hoverDelay = hoverDelay
    }

    var state: IslandState {
        if isExpanded { return .expanded }
        return .collapsed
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
        withAnimation(Self.animation) { isExpanded = expanded }
    }
}
