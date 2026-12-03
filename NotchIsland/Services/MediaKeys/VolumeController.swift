import AudioToolbox
import CoreAudio
import Foundation
import Observation
import OSLog

/// Głośność domyślnego urządzenia wyjściowego (0…1).
@MainActor
protocol VolumeControlling: AnyObject {
    /// `false`, gdy urządzenie nie pozwala zmieniać głośności (np. HDMI) — wtedy klawisze idą do systemu.
    var canSetVolume: Bool { get }
    var canMute: Bool { get }
    var volume: Float { get }
    var isMuted: Bool { get }
    func setVolume(_ volume: Float)
    func setMuted(_ muted: Bool)
}

/// CoreAudio: `VirtualMainVolume` i `Mute` domyślnego wyjścia. Śledzi zmianę urządzenia
/// (słuchawki, AirPods) przez nasłuch `DefaultOutputDevice`.
@MainActor
final class CoreAudioVolumeController: VolumeControlling {
    private(set) var deviceID: AudioDeviceID
    private var listener: AudioObjectPropertyListenerBlock?

    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "Volume")
    private static let defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    init() {
        deviceID = Self.defaultOutputDevice()
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.defaultDeviceChanged() }
        }
        var address = Self.defaultDeviceAddress
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        if status == noErr { self.listener = listener }
    }

    /// Usuwa nasłuch zmiany urządzenia. Kontroler zwykle żyje tyle co aplikacja.
    func invalidate() {
        guard let listener else { return }
        var address = Self.defaultDeviceAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        self.listener = nil
    }

    var canSetVolume: Bool { isSettable(Self.volumeAddress) }
    var canMute: Bool { isSettable(Self.muteAddress) }

    var volume: Float {
        var value = Float32(0)
        return read(Self.volumeAddress, into: &value) ? value : 0
    }

    var isMuted: Bool {
        var value = UInt32(0)
        return read(Self.muteAddress, into: &value) && value != 0
    }

    func setVolume(_ volume: Float) {
        var value = Float32(min(max(volume, 0), 1))
        write(Self.volumeAddress, value: &value)
    }

    func setMuted(_ muted: Bool) {
        var value = UInt32(muted ? 1 : 0)
        write(Self.muteAddress, value: &value)
    }

    // MARK: CoreAudio

    private static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    private static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    private func defaultDeviceChanged() {
        let newID = Self.defaultOutputDevice()
        guard newID != deviceID else { return }
        Self.logger.info("Zmiana urządzenia wyjściowego: \(self.deviceID) → \(newID)")
        deviceID = newID
    }

    private static func defaultOutputDevice() -> AudioDeviceID {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = defaultDeviceAddress
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr ? device : AudioDeviceID(kAudioObjectUnknown)
    }

    private func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        guard deviceID != kAudioObjectUnknown, AudioObjectHasProperty(deviceID, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr && settable.boolValue
    }

    private func read<Value: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, into value: inout Value) -> Bool {
        var address = address
        var size = UInt32(MemoryLayout<Value>.size)
        guard deviceID != kAudioObjectUnknown, AudioObjectHasProperty(deviceID, &address) else { return false }
        return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr
    }

    private func write<Value: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, value: inout Value) {
        var address = address
        let size = UInt32(MemoryLayout<Value>.size)
        guard deviceID != kAudioObjectUnknown else { return }
        let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
        if status != noErr {
            Self.logger.error("Nie udało się zapisać właściwości \(address.mSelector): \(status)")
        }
    }
}

@MainActor
final class MockVolumeController: VolumeControlling {
    var canSetVolume = true
    var canMute = true
    var volume: Float
    var isMuted: Bool

    init(volume: Float = 0.5, isMuted: Bool = false) {
        self.volume = volume
        self.isMuted = isMuted
    }

    func setVolume(_ volume: Float) { self.volume = volume }
    func setMuted(_ muted: Bool) { isMuted = muted }
}
