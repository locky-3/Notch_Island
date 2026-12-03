import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent w pasku menu: bez ikony w Docku, nawet gdy Info.plist zostanie pominięty.
        NSApp.setActivationPolicy(.accessory)
    }
}
