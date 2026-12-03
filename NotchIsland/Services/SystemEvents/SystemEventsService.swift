import AppKit
import CoreAudio
import CoreMediaIO
import OSLog

/// Źródło zdarzeń systemowych dla wyspy.
@MainActor
protocol SystemEventsServicing: AnyObject {
    func start(onEvent: @escaping @MainActor (SystemEvent) -> Void)
    func stop()
}

/// Zdarzenia z publicznych API, bez dodatkowych uprawnień:
/// - uruchomienie aplikacji: `NSWorkspace.didLaunchApplicationNotification`;
/// - wyjście audio: nasłuch `DefaultOutputDevice` w CoreAudio;
/// - mikrofon i kamera w użyciu: `DeviceIsRunningSomewhere` (CoreAudio, CoreMediaIO);
/// - odblokowanie ekranu: rozproszone powiadomienie `com.apple.screenIsUnlocked`;
/// - schowek: licznik zmian `NSPasteboard.general` sprawdzany co 1 s (macOS nie wysyła powiadomień
///   o schowku). Czytamy tylko typy danych, nigdy treść.
@MainActor
final class SystemEventsService: SystemEventsServicing {
    private var onEvent: (@MainActor (SystemEvent) -> Void)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var clipboardTask: Task<Void, Never>?
    private var audioListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var cameraListeners: [(CMIOObjectID, CMIOObjectPropertyAddress, CMIOObjectPropertyListenerBlock)] = []
    private var inputDevice: AudioObjectID = 0
    private var micInUse = false
    private var cameraInUse = false

    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "SystemEvents")

    func start(onEvent: @escaping @MainActor (SystemEvent) -> Void) {
        guard self.onEvent == nil else { return }
        self.onEvent = onEvent
        observeAppLaunches()
        observeScreenUnlock()
        observeAudioOutput()
        observeMicrophone()
        observeCamera()
        observeClipboard()
    }

    func stop() {
        onEvent = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers.removeAll()
        clipboardTask?.cancel()
        clipboardTask = nil
        for (object, address, block) in audioListeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
        audioListeners.removeAll()
        for (object, address, block) in cameraListeners {
            var address = address
            CMIOObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
        cameraListeners.removeAll()
        micInUse = false
        cameraInUse = false
    }

    private func emit(_ event: SystemEvent) { onEvent?(event) }

    // MARK: Aplikacje i ekran

    private func observeAppLaunches() {
        let center = NSWorkspace.shared.notificationCenter
        let observer = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let name = app?.localizedName
            let url = app?.bundleURL
            let isRegular = app?.activationPolicy == .regular
            let isSelf = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            MainActor.assumeIsolated {
                guard let name, isRegular, !isSelf else { return }
                self?.emit(.appLaunched(name: name, bundleURL: url))
            }
        }
        observers.append((center, observer))
    }

    private func observeScreenUnlock() {
        let center = DistributedNotificationCenter.default()
        let observer = center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.emit(.screenUnlocked) }
        }
        observers.append((center, observer))
    }

    // MARK: Audio

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ handler: @escaping @MainActor () -> Void) {
        var address = Self.address(selector)
        let block: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { handler() } }
        if AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr {
            audioListeners.append((object, address, block))
        }
    }

    private func observeAudioOutput() {
        listen(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
            self?.outputDeviceChanged()
        }
    }

    private func outputDeviceChanged() {
        guard let device = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) else { return }
        let transport = Self.read(device, kAudioDevicePropertyTransportType, as: UInt32.self) ?? 0
        // Wbudowane głośniki to powrót do normalnego stanu, nie zdarzenie.
        guard transport != kAudioDeviceTransportTypeBuiltIn else { return }
        let name = Self.deviceName(device) ?? "Urządzenie audio"
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        emit(.audioOutputConnected(name: name, isBluetooth: bluetooth))
    }

    private func observeMicrophone() {
        listen(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) { [weak self] in
            self?.attachInputDevice()
        }
        attachInputDevice()
    }

    private func attachInputDevice() {
        if let index = audioListeners.firstIndex(where: { $0.0 == inputDevice && $0.1.mSelector == kAudioDevicePropertyDeviceIsRunningSomewhere }) {
            let (object, address, block) = audioListeners.remove(at: index)
            var removed = address
            AudioObjectRemovePropertyListenerBlock(object, &removed, .main, block)
        }
        guard let device = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice) else { return }
        inputDevice = device
        listen(device, kAudioDevicePropertyDeviceIsRunningSomewhere) { [weak self] in self?.microphoneChanged() }
        microphoneChanged()
    }

    private func microphoneChanged() {
        let running = (Self.read(inputDevice, kAudioDevicePropertyDeviceIsRunningSomewhere, as: UInt32.self) ?? 0) != 0
        guard running != micInUse else { return }
        micInUse = running
        emit(.microphoneInUse(running))
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        let device = read(AudioObjectID(kAudioObjectSystemObject), selector, as: AudioObjectID.self) ?? 0
        return device == kAudioObjectUnknown ? nil : device
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, as type: T.Type) -> T? where T: BitwiseCopyable {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }

    private static func deviceName(_ device: AudioObjectID) -> String? {
        var address = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    // MARK: Kamera

    private static func cmioAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }

    private func observeCamera() {
        for device in Self.cameraDevices() {
            var address = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.cameraChanged() }
            }
            if CMIOObjectAddPropertyListenerBlock(device, &address, .main, block) == noErr {
                cameraListeners.append((device, address, block))
            }
        }
        cameraChanged()
    }

    private func cameraChanged() {
        let running = Self.cameraDevices().contains { device in
            var address = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            var value: UInt32 = 0
            var used: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr && value != 0
        }
        guard running != cameraInUse else { return }
        cameraInUse = running
        emit(.cameraInUse(running))
    }

    private static func cameraDevices() -> [CMIOObjectID] {
        var address = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return [] }
        return devices
    }

    // MARK: Schowek

    private func observeClipboard() {
        clipboardTask = Task { [weak self] in
            var lastCount = NSPasteboard.general.changeCount
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                let pasteboard = NSPasteboard.general
                guard pasteboard.changeCount != lastCount else { continue }
                lastCount = pasteboard.changeCount
                if let content = Self.classify(pasteboard.types ?? []) {
                    let app = NSWorkspace.shared.frontmostApplication
                    emit(.copied(content, appName: app?.localizedName, bundleURL: app?.bundleURL))
                }
            }
        }
    }

    /// Rodzaj skopiowanych danych z samych typów (konwencja nspasteboard.org dla haseł).
    nonisolated static func classify(_ types: [NSPasteboard.PasteboardType]) -> ClipboardContent? {
        let names = Set(types.map(\.rawValue))
        // Dane tymczasowe i generowane automatycznie (np. przez menedżery schowka) pomijamy.
        if names.contains("org.nspasteboard.TransientType") || names.contains("org.nspasteboard.AutoGeneratedType") { return nil }
        if names.contains("org.nspasteboard.ConcealedType") { return .password }
        if types.contains(.fileURL) { return .file }
        if types.contains(.png) || types.contains(.tiff) { return .image }
        if types.contains(.string) { return .text }
        return nil
    }
}

@MainActor
final class MockSystemEventsService: SystemEventsServicing {
    private var onEvent: (@MainActor (SystemEvent) -> Void)?
    private(set) var isRunning = false

    func start(onEvent: @escaping @MainActor (SystemEvent) -> Void) {
        self.onEvent = onEvent
        isRunning = true
    }

    func stop() {
        onEvent = nil
        isRunning = false
    }

    func send(_ event: SystemEvent) { onEvent?(event) }
}
