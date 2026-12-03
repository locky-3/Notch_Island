import Foundation

/// Zmiana pokazywana przez HUD.
enum HUDEvent: Sendable, Equatable {
    case volume(level: Float, isMuted: Bool)
    case brightness(level: Float)
}

/// Decyduje, co zrobić z naciśnięciem klawisza: obsłużyć samemu (zjeść zdarzenie,
/// zmienić wartość, zgłosić `HUDEvent`) albo przepuścić do systemu.
@MainActor
final class MediaKeyHandler {
    enum Disposition: Equatable {
        /// Obsłużone przez nas; systemowy HUD się nie pokaże.
        case consume
        /// Zdarzenie idzie dalej do systemu.
        case pass
    }

    private let volume: any VolumeControlling
    private let brightness: any BrightnessControlling
    private let brightnessReadbackDelay: Duration
    private var readbackTask: Task<Void, Never>?

    var onEvent: (@MainActor (HUDEvent) -> Void)?

    init(
        volume: any VolumeControlling,
        brightness: any BrightnessControlling,
        brightnessReadbackDelay: Duration = .milliseconds(150)
    ) {
        self.volume = volume
        self.brightness = brightness
        self.brightnessReadbackDelay = brightnessReadbackDelay
    }

    func handle(_ press: MediaKeyPress) -> Disposition {
        if press.key.isVolume {
            return handleVolume(press)
        }
        return handleBrightness(press)
    }

    private func handleVolume(_ press: MediaKeyPress) -> Disposition {
        let canHandle = press.key == .mute ? volume.canMute : volume.canSetVolume
        guard canHandle else { return .pass }
        // Puszczenie klawisza też zjadamy, żeby system nie dostał samego „key up”.
        guard press.isDown else { return .consume }

        switch press.key {
        case .mute:
            // Powtórzenie przy przytrzymaniu nie przełącza wyciszenia w kółko.
            if !press.isRepeat { volume.setMuted(!volume.isMuted) }
        case .volumeUp, .volumeDown:
            let up = press.key == .volumeUp
            // Głośniej przy wyciszeniu: najpierw wyłącz wyciszenie (jak w systemie).
            if up, volume.isMuted, volume.canMute { volume.setMuted(false) }
            volume.setVolume(LevelStep.next(from: volume.volume, up: up, fine: press.isFineStep))
        default:
            break
        }
        onEvent?(.volume(level: volume.volume, isMuted: volume.isMuted))
        return .consume
    }

    private func handleBrightness(_ press: MediaKeyPress) -> Disposition {
        guard brightness.canSetBrightness, let current = brightness.brightness else {
            // Bez DisplayServices zmienia system; HUD pokazuje wartość odczytaną po chwili.
            if press.isDown { scheduleBrightnessReadback() }
            return .pass
        }
        guard press.isDown else { return .consume }
        let level = LevelStep.next(from: current, up: press.key == .brightnessUp, fine: press.isFineStep)
        brightness.setBrightness(level)
        onEvent?(.brightness(level: brightness.brightness ?? level))
        return .consume
    }

    private func scheduleBrightnessReadback() {
        readbackTask?.cancel()
        readbackTask = Task { [weak self, brightnessReadbackDelay] in
            try? await Task.sleep(for: brightnessReadbackDelay)
            guard let self, !Task.isCancelled, let level = self.brightness.brightness else { return }
            self.onEvent?(.brightness(level: level))
        }
    }
}
