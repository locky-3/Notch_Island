import AppKit

/// Przezroczysty panel nad paskiem menu, w którym rysuje się wyspa.
///
/// Nie aktywuje aplikacji, nie staje się kluczowy, jest widoczny na wszystkich Spaces
/// i nad aplikacjami pełnoekranowymi. Kliknięcia przepuszcza, dopóki kursor nie jest
/// nad wyspą (`ignoresMouseEvents` przełącza `NotchWindowController`).
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit domyślnie spycha okna pod pasek menu; wyspa ma leżeć dokładnie na górnej krawędzi.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
