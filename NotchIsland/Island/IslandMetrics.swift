import CoreGraphics

/// Wymiary wyspy w poszczególnych stanach.
enum IslandMetrics {
    /// Szerokość pola na widok modułu po lewej i prawej stronie notcha (stan compact).
    static let compactSideWidth: CGFloat = 40
    /// Minimalna szerokość rozwiniętej wyspy (bez uszu).
    static let expandedMinWidth: CGFloat = 460
    /// Wysokość treści pod notchem w stanie expanded.
    static let expandedContentHeight: CGFloat = 150
    /// Promień wklęsłych górnych rogów przy notchu (na ekranie bez notcha: 0).
    static let notchEarRadius: CGFloat = 6
    /// Promień dolnych rogów notcha.
    static let notchBottomRadius: CGFloat = 10
    static let expandedBottomRadius: CGFloat = 28
    /// Odstęp treści od krawędzi rozwiniętej wyspy.
    static let expandedPadding: CGFloat = 20
}
