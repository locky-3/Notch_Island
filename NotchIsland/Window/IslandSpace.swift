import AppKit
import OSLog

/// Stała „przestrzeń” systemu nad wszystkimi biurkami, jak ta z paskiem menu.
///
/// Okno z `.canJoinAllSpaces` jest rysowane osobno na każdym biurku, więc przy przesuwaniu
/// biurek gestem stara wyspa odjeżdża razem ze starym pulpitem. Okno dodane do tej
/// przestrzeni stoi w miejscu jak sprzętowy notch. To prywatne API SkyLight (tak samo
/// robią inne aplikacje notcha); funkcje ładujemy dynamicznie i bez nich wracamy do
/// zwykłego zachowania okna.
@MainActor
final class IslandSpace {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Void
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias SpacesChange = @convention(c) (Int32, CFArray) -> Void
    private typealias WindowsToSpaces = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias DisplaySpace = @convention(c) (Int32, CFString) -> UInt64
    private typealias SpaceType = @convention(c) (Int32, UInt64) -> Int32

    /// Typ przestrzeni aplikacji na pełnym ekranie (`CGSSpaceGetType`).
    private static let fullScreenSpaceType: Int32 = 4

    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "IslandSpace")

    private let connection: Int32
    private let space: UInt64
    private let destroy: SpaceDestroy
    private let hide: SpacesChange
    private let addWindows: WindowsToSpaces
    private let removeWindows: WindowsToSpaces
    private let displaySpace: DisplaySpace?
    private let spaceType: SpaceType?

    /// `nil`, gdy system nie udostępnia potrzebnych funkcji.
    init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else {
            Self.logger.notice("SkyLight niedostępny; wyspa przesuwa się z biurkami")
            return nil
        }
        func load<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        guard let defaultConnection = load("_CGSDefaultConnection", as: DefaultConnection.self),
              let create = load("CGSSpaceCreate", as: SpaceCreate.self),
              let destroy = load("CGSSpaceDestroy", as: SpaceDestroy.self),
              let setLevel = load("CGSSpaceSetAbsoluteLevel", as: SpaceSetLevel.self),
              let show = load("CGSShowSpaces", as: SpacesChange.self),
              let hide = load("CGSHideSpaces", as: SpacesChange.self),
              let addWindows = load("CGSAddWindowsToSpaces", as: WindowsToSpaces.self),
              let removeWindows = load("CGSRemoveWindowsFromSpaces", as: WindowsToSpaces.self)
        else {
            Self.logger.notice("Brak funkcji SkyLight; wyspa przesuwa się z biurkami")
            return nil
        }
        connection = defaultConnection()
        space = create(connection, 1, nil)
        guard space != 0 else { return nil }
        self.destroy = destroy
        self.hide = hide
        self.addWindows = addWindows
        self.removeWindows = removeWindows
        displaySpace = load("CGSManagedDisplayGetCurrentSpace", as: DisplaySpace.self)
        spaceType = load("CGSSpaceGetType", as: SpaceType.self)
        setLevel(connection, space, Int32.max)
        show(connection, [NSNumber(value: space)] as CFArray)
    }

    func add(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        addWindows(connection, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
    }

    func remove(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        removeWindows(connection, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
    }

    /// Czy na ekranie jest teraz biurko aplikacji pełnoekranowej (np. film w YouTube,
    /// Netflix, Safari na pełnym ekranie). `false`, gdy nie da się tego ustalić.
    func isFullScreenActive(on screen: NSScreen) -> Bool {
        guard let displaySpace, let spaceType,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
              let uuidString = CFUUIDCreateString(nil, uuid)
        else { return false }
        let current = displaySpace(connection, uuidString)
        return current != 0 && spaceType(connection, current) == Self.fullScreenSpaceType
    }

    func invalidate() {
        hide(connection, [NSNumber(value: space)] as CFArray)
        destroy(connection, space)
    }
}
