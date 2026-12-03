import Foundation
import IOKit.ps
import Observation

struct PowerState: Equatable, Sendable {
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let minutesToFull: Int?
}

@MainActor
protocol PowerService: AnyObject, Observable {
    var state: PowerState? { get }
    func start(onChange: @escaping @MainActor (PowerState?) -> Void)
    func stop()
}

@MainActor
@Observable
final class SystemPowerService: PowerService {
    private(set) var state: PowerState?
    @ObservationIgnored private var onChange: (@MainActor (PowerState?) -> Void)?
    @ObservationIgnored private var observation: PowerSourceObservation?

    func start(onChange: @escaping @MainActor (PowerState?) -> Void) {
        self.onChange = onChange
        if observation == nil { observation = PowerSourceObservation(service: self) }
        state = Self.readBattery()
        onChange(state)
    }

    func stop() {
        observation = nil
        onChange = nil
    }

    fileprivate func refresh() {
        let reading = Self.readBattery()
        guard reading != state else { return }
        state = reading
        onChange?(reading)
    }

    private static func readBattery() -> PowerState? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  details[kIOPSIsPresentKey] as? Bool != false,
                  let capacity = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }

            let percentage = Int((Double(min(max(capacity, 0), maximum)) / Double(maximum) * 100).rounded())
            let isCharging = details[kIOPSIsChargingKey] as? Bool ?? false
            let estimate = details[kIOPSTimeToFullChargeKey] as? Int
            return PowerState(
                percentage: percentage,
                isCharging: isCharging,
                isPluggedIn: details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                minutesToFull: isCharging ? estimate.flatMap { $0 >= 0 ? $0 : nil } : nil
            )
        }

        return nil
    }
}

private final class PowerSourceObservation {
    private weak var service: SystemPowerService?
    private var source: CFRunLoopSource?

    @MainActor
    init?(service: SystemPowerService) {
        self.service = service
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            // The source is installed exclusively on the main run loop.
            MainActor.assumeIsolated {
                let observation = Unmanaged<PowerSourceObservation>.fromOpaque(context).takeUnretainedValue()
                observation.service?.refresh()
            }
        }, context)?.takeRetainedValue() else { return nil }

        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}

@MainActor
@Observable
final class MockPowerService: PowerService {
    private(set) var state: PowerState?
    @ObservationIgnored private var onChange: (@MainActor (PowerState?) -> Void)?

    init(state: PowerState? = nil) {
        self.state = state
    }

    func start(onChange: @escaping @MainActor (PowerState?) -> Void) {
        self.onChange = onChange
        onChange(state)
    }

    func stop() { onChange = nil }

    func update(_ state: PowerState?) {
        self.state = state
        onChange?(state)
    }
}
