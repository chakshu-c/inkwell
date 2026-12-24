import AppKit
import InkwellCore

/// Starts Inkwell as a menu bar app: no Dock icon, which is also what lets the overlay
/// appear over other apps' full-screen windows.
@MainActor
public enum InkwellApp {
    public static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(Stage.policy)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: AppModel?
    private(set) var overlay: OverlayController?
    private(set) var windows: Windows?
    private(set) var menuBar: MenuBar?
    private var quitSignal: DispatchSourceSignal?
    /// Tests swap in a clock they control.
    var time = TimeSource.system

    /// Set INKWELL_DATA_DIR to try things out without touching your real study log.
    private var dataDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["INKWELL_DATA_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appendingPathComponent("Inkwell", isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel(directory: dataDirectory, time: time)
        let overlay = OverlayController(model: model)
        let windows = Windows(model: model)
        overlay.coverChanged = { windows.coverChanged($0) }
        windows.didClose = { overlay.isCovering ? overlay.focusCover() : overlay.handBackKeyboard() }
        model.overlayChanged = { overlay.update() }
        model.faceChanged = { overlay.redraw() }
        model.hasNews = { overlay.speakUp() }
        model.openWindow = { windows.showMain($0) }
        model.openSettings = { windows.showSettings($0) }
        self.model = model
        self.overlay = overlay
        self.windows = windows
        menuBar = MenuBar(model: model)
        NSApp.mainMenu = mainMenu(model)

        // Being told to stop from outside, as install.sh does, still saves your session.
        signal(SIGTERM, SIG_IGN)
        let quitSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quitSignal.setEventHandler { NSApp.terminate(nil) }
        quitSignal.resume()
        self.quitSignal = quitSignal

        // Filling the screen is right when you open the app, and rude when it opens itself.
        if model.settings.showsTimerAtLaunch, !openedAtLogin || model.presence == .mini { model.showOverlay() }
        // A small timer in a corner is easy to miss, so it says hello.
        if !openedAtLogin { overlay.speakUp() }
    }

    /// Opening the app again, from Spotlight or Applications, brings the timer back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model?.reopen()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.prepareToQuit()
        return .terminateNow
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Never seen, since the app has no menu bar of its own, but it is what makes Copy,
    /// Paste, Close and Quit work from the keyboard.
    private func mainMenu(_ model: AppModel) -> NSMenu {
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            return item
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        let menu = NSMenu()
        menu.addItem(submenu("Inkwell", [
            ActionItem(title: "Settings…", key: ",") { model.openSettings(nil) },
            .separator(),
            item("Quit Inkwell", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        menu.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        menu.addItem(submenu("Window", [
            ActionItem(title: "Inkwell", key: "0") { model.openWindow(nil) },
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        ]))
        return menu
    }
}
