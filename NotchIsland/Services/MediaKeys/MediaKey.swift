import CoreGraphics

/// Klawisz specjalny z rzędu funkcyjnego (zdarzenie NX_SYSDEFINED, subtype 8).
enum MediaKey: Int, Sendable, CaseIterable {
    // Wartości NX_KEYTYPE_* z IOKit/hidsystem/ev_keymap.h.
    case volumeUp = 0
    case volumeDown = 1
    case brightnessUp = 2
    case brightnessDown = 3
    case mute = 7

    var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }
    var isBrightness: Bool { self == .brightnessUp || self == .brightnessDown }
}

/// Jedno naciśnięcie albo puszczenie klawisza specjalnego.
struct MediaKeyPress: Sendable, Equatable {
    static let systemDefinedEventType: UInt32 = 14   // NX_SYSDEFINED
    static let auxControlButtonsSubtype: Int16 = 8   // NX_SUBTYPE_AUX_CONTROL_BUTTONS

    let key: MediaKey
    let isDown: Bool
    let isRepeat: Bool
    /// Shift+Option: drobny krok (1/64), jak w systemowym HUD.
    let isFineStep: Bool

    /// Dekoduje pole `data1` zdarzenia: bity 16–31 to kod klawisza, bity 8–15 stan
    /// (0xA wciśnięty, 0xB puszczony), bit 0 powtórzenie. `nil` dla innych klawiszy.
    init?(data1: Int, flags: CGEventFlags) {
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0xFFFF
        let state = (keyFlags & 0xFF00) >> 8
        guard let key = MediaKey(rawValue: keyCode), state == 0xA || state == 0xB else { return nil }
        self.init(
            key: key,
            isDown: state == 0xA,
            isRepeat: keyFlags & 0x1 != 0,
            isFineStep: flags.contains(.maskShift) && flags.contains(.maskAlternate)
        )
    }

    init(key: MediaKey, isDown: Bool, isRepeat: Bool = false, isFineStep: Bool = false) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
        self.isFineStep = isFineStep
    }

    /// Wartość `data1` dla tego naciśnięcia (testy i symulacja zdarzeń).
    var data1: Int {
        (key.rawValue << 16) | ((isDown ? 0xA : 0xB) << 8) | (isRepeat ? 1 : 0)
    }
}

/// Krok głośności i jasności: 1/16 skali, z Shift+Option 1/64. Wartość przyciąga się
/// do siatki kroku, tak jak w systemie: 0,30 w górę → 0,3125, w dół → 0,25.
enum LevelStep {
    static let normal: Float = 1.0 / 16
    static let fine: Float = 1.0 / 64

    static func size(fine: Bool) -> Float { fine ? Self.fine : normal }

    static func next(from value: Float, up: Bool, fine: Bool) -> Float {
        let step = size(fine: fine)
        let position = min(max(value, 0), 1) / step
        let epsilon: Float = 0.001
        let target = up ? (position + epsilon).rounded(.down) + 1 : (position - epsilon).rounded(.up) - 1
        return min(max(target * step, 0), 1)
    }
}
