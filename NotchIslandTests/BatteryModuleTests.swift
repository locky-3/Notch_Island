import Testing
@testable import NotchIsland

@MainActor
struct BatteryModuleTests {
    @Test func reportsThresholdCrossingsOnceAndChoosesMostUrgentLevel() async {
        let power = MockPowerService(state: battery(50))
        let module = BatteryModule(service: power)
        module.start()
        power.update(battery(20))
        power.update(battery(19))
        power.update(battery(10))
        power.update(battery(9))
        power.update(battery(30))
        power.update(battery(8))
        module.stop()

        let updates = await alerts(from: module)
        #expect(updates == ["low", "critical", "critical"])
    }

    @Test func alertsOnConnectionAndSuppressesLowBatteryWhilePluggedIn() async {
        let power = MockPowerService(state: battery(25))
        let module = BatteryModule(service: power)
        module.start()
        power.update(battery(25, pluggedIn: true))
        power.update(battery(18, pluggedIn: true))
        power.update(battery(10, pluggedIn: true))
        power.update(battery(10))
        module.stop()

        let updates = await alerts(from: module)
        #expect(updates == ["connected", "critical"])
    }

    @Test func existingStateAtStartDoesNotTriggerAnAlert() async {
        let power = MockPowerService(state: battery(8, pluggedIn: true))
        let module = BatteryModule(service: power)
        module.start()
        module.stop()

        let updates = await alerts(from: module)
        #expect(updates.isEmpty)
    }

    private func battery(_ percentage: Int, pluggedIn: Bool = false) -> PowerState {
        PowerState(percentage: percentage, isCharging: pluggedIn,
                   isPluggedIn: pluggedIn, minutesToFull: nil)
    }

    private func alerts(from module: BatteryModule) async -> [String] {
        var keys: [String] = []
        for await update in module.activityUpdates {
            switch update {
            case .show(let activity):
                #expect(activity.priority == .high)
                // Ładowarka: 4 s na animację ładowania; ostrzeżenia: 3 s.
                #expect(activity.lifetime == .timed(.seconds(activity.key == "connected" ? 4 : 3)))
                keys.append(activity.key)
            case .end:
                continue
            case .endAll:
                return keys
            }
        }
        return keys
    }
}
