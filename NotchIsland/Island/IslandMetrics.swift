import CoreGraphics

/// Wymiary wyspy w poszczególnych stanach.
enum IslandMetrics {
    /// Szerokość pola na widok modułu po lewej i prawej stronie notcha (stan compact).
    static let compactSideWidth: CGFloat = 40
    /// Odstęp między lewą i prawą częścią treści w pigułce (ekran bez notcha: nie ma
    /// wycięcia, więc obie części stoją obok siebie).
    static let pillContentSpacing: CGFloat = 10
    /// Minimalna szerokość rozwiniętej wyspy (bez uszu).
    static let expandedMinWidth: CGFloat = 400
    /// Wysokość treści pod notchem w stanie expanded.
    static let expandedContentHeight: CGFloat = 132
    /// Promień wklęsłych górnych rogów przy notchu (na ekranie bez notcha: 0).
    static let notchEarRadius: CGFloat = 5
    /// O ile zwinięta wyspa jest mniejsza od notcha z każdej strony (i od dołu).
    static let collapsedInset: CGFloat = 1.5
    /// Promień dolnych rogów notcha.
    static let notchBottomRadius: CGFloat = 9
    static let expandedBottomRadius: CGFloat = 26
    /// Odstęp treści od krawędzi rozwiniętej wyspy.
    static let expandedPadding: CGFloat = 18
}
