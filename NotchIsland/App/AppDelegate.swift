import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent w pasku menu: bez ikony w Docku, nawet gdy Info.plist zostanie pominięty.
        NSApp.setActivationPolicy(.accessory)

        let controller = NotchWindowController()
        controller.start()
        windowController = controller
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.stop()
    }
}
