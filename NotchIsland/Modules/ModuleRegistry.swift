/// Lista modułów wyspy. Rejestracja modułu = jedna linia `modules.append(...)`.
@MainActor
enum ModuleRegistry {
    static func makeModules() -> [any IslandModule] {
        var modules: [any IslandModule] = []
        #if DEBUG
        modules.append(DemoModule())
        #endif
        modules.append(BatteryModule())
        modules.append(MusicModule())
        modules.append(HUDModule())
        modules.append(CalendarModule())
        modules.append(TimerModule.shared)
        modules.append(ShelfModule())
        modules.append(SystemEventsModule())
        modules.append(MonitorModule())
        modules.append(WeatherModule())
        return modules
    }
}
