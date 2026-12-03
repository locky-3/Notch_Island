import CoreGraphics
import Foundation

/// Jasność wbudowanego ekranu (0…1).
@MainActor
protocol BrightnessControlling: AnyObject {
    /// `false`, gdy nie da się ustawiać jasności — wtedy klawisze idą do systemu,
    /// a HUD pokazuje wartość odczytaną po zmianie systemowej.
    var canSetBrightness: Bool { get }
    /// `nil`, gdy jasności nie da się odczytać.
    var brightness: Float? { get }
    func setBrightness(_ brightness: Float)
}

/// Prywatny DisplayServices ładowany przez `dlopen`. Brak frameworka albo symbolu
/// nie powoduje błędu: kontroler po prostu zgłasza, że nic nie potrafi.
@MainActor
final class DisplayServicesBrightnessController: BrightnessControlling {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

    private let getter: GetBrightness?
    private let setter: SetBrightness?

    init() {
        let handle = dlopen(Self.frameworkPath, RTLD_LAZY)
        getter = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
            .map { unsafeBitCast($0, to: GetBrightness.self) }
        setter = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
            .map { unsafeBitCast($0, to: SetBrightness.self) }
    }

    var canSetBrightness: Bool { setter != nil && brightness != nil }

    var brightness: Float? {
        guard let getter, let display = Self.builtInDisplay() else { return nil }
        var value: Float = 0
        return getter(display, &value) == 0 ? value : nil
    }

    func setBrightness(_ brightness: Float) {
        guard let setter, let display = Self.builtInDisplay() else { return }
        _ = setter(display, min(max(brightness, 0), 1))
    }

    /// Wbudowany ekran; zewnętrznych monitorów DisplayServices zwykle nie obsługuje.
    private static func builtInDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}

@MainActor
final class MockBrightnessController: BrightnessControlling {
    var canSetBrightness = true
    var brightness: Float?

    init(brightness: Float? = 0.5) {
        self.brightness = brightness
    }

    func setBrightness(_ brightness: Float) { self.brightness = brightness }
}
