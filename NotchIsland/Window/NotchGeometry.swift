import AppKit

/// Położenie notcha (albo wirtualnej pigułki) na ekranie, w globalnych współrzędnych AppKit
/// (początek w lewym dolnym rogu ekranu głównego, oś Y w górę).
///
/// Czysta wartość: liczy się z parametrów ekranu, więc da się ją testować bez `NSScreen`.
struct NotchGeometry: Equatable, Sendable {
    /// Rozmiar pigułki na ekranie bez notcha.
    /// Bezczynna pigułka na ekranie bez notcha: mała, bo nie zasłania żadnego wycięcia.
    static let virtualPillSize = CGSize(width: 120, height: 32)

    let screenFrame: CGRect
    /// Prostokąt notcha (albo pigułki), przyklejony do górnej krawędzi ekranu.
    let notchRect: CGRect
    let hasNotch: Bool

    /// - Parameters:
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top` (wysokość notcha, 0 gdy go nie ma).
    ///   - auxiliaryTopLeftArea: `NSScreen.auxiliaryTopLeftArea`, pas paska menu na lewo od notcha.
    ///   - auxiliaryTopRightArea: `NSScreen.auxiliaryTopRightArea`, pas na prawo od notcha.
    init(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?
    ) {
        self.screenFrame = screenFrame

        // Liczymy z szerokości, a nie z położenia pasów: dzięki temu wynik nie zależy od tego,
        // czy system poda je w układzie ekranu, czy globalnym.
        if let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea, safeAreaTop > 0 {
            let width = screenFrame.width - left.width - right.width
            if width > 0 {
                notchRect = CGRect(
                    x: screenFrame.minX + left.width,
                    y: screenFrame.maxY - safeAreaTop,
                    width: width,
                    height: safeAreaTop
                )
                hasNotch = true
                return
            }
        }

        let pill = Self.virtualPillSize
        notchRect = CGRect(
            x: screenFrame.midX - pill.width / 2,
            y: screenFrame.maxY - pill.height,
            width: pill.width,
            height: pill.height
        )
        hasNotch = false
    }

    @MainActor
    init(screen: NSScreen) {
        self.init(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: screen.auxiliaryTopRightArea
        )
    }

    /// Prostokąt o podanym rozmiarze wyśrodkowany nad notchem i przyklejony do górnej krawędzi
    /// ekranu. Służy do ramki panelu i do obszaru wyspy, który przechwytuje kursor.
    func topCenteredRect(size: CGSize) -> CGRect {
        CGRect(
            x: notchRect.midX - size.width / 2,
            y: screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// Ekran, na którym ma siedzieć wyspa: pierwszy z notchem, w przeciwnym razie główny.
    @MainActor
    static func preferredScreen(among screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        screens.first { NotchGeometry(screen: $0).hasNotch } ?? NSScreen.main ?? screens.first
    }
}
