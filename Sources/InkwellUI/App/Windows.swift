import AppKit
import SwiftUI

/// Opens the Inkwell window and Settings, and keeps them above the cover.
@MainActor
final class Windows: NSObject, NSWindowDelegate {
    private let model: AppModel
    private(set) var main: NSWindow?
    private(set) var settings: NSWindow?
    let place = MainPlace()
    let settingsPlace = SettingsPlace()
    private var isCovering = false
    /// Called when one of these windows closes, so the cover can take the keyboard back.
    var didClose: () -> Void = {}

    init(model: AppModel) {
        self.model = model
        super.init()
        model.settings.onChange { [weak self] old, new in
            if old.paper != new.paper { self?.matchPaper() }
        }
    }

    /// Opens the window at a page, or wherever you left it.
    func showMain(_ tab: MainTab?) {
        if let tab { place.tab = tab }
        if let main { return present(main) }
        let controller = NSHostingController(rootView: MainScreen(model: model, place: place))
        // Otherwise every change has the whole page measured at several sizes over, to find out
        // how small and how large the window may be. For the graph that took over a second.
        controller.sizingOptions = []
        let window = NSWindow(contentViewController: controller)
        window.title = "Inkwell"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 1040, height: 740))
        window.contentMinSize = NSSize(width: 820, height: 600)
        main = window
        matchPaper()
        present(window, remembering: "Main")
        lineUpButtons()
        letGoOfFields(in: window)
    }

    func showSettings(_ page: SettingsPage?) {
        if let page { settingsPlace.page = page }
        if let settings { return present(settings) }
        let controller = NSHostingController(rootView: SettingsScreen(model: model, place: settingsPlace))
        controller.sizingOptions = [] // The window decides the size, and long pages scroll.
        let window = NSWindow(contentViewController: controller)
        window.title = "Inkwell Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 800, height: 680))
        window.contentMinSize = NSSize(width: 790, height: 460)
        settings = window
        present(window, remembering: "Settings")
        letGoOfFields(in: window)
    }

    /// AppKit puts the cursor in the first field, where a stray key would change something.
    private func letGoOfFields(in window: NSWindow) {
        DispatchQueue.main.async {
            if window.firstResponder is NSText { window.makeFirstResponder(nil) }
        }
    }

    private func present(_ window: NSWindow, remembering name: String? = nil) {
        if let name {
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.center()
            window.setFrameAutosaveName("Inkwell \(name)")
        }
        window.level = level
        if Stage.staysBehind {
            window.ignoresMouseEvents = true
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        window.orderFrontRegardless()
    }

    /// The cover sits above ordinary windows, so these have to sit above the cover.
    /// It also means you can watch the timer change behind Settings as you try things.
    private var level: NSWindow.Level {
        if isCovering { return NSWindow.Level(rawValue: Stage.front.rawValue + 1) }
        return Stage.staysBehind ? Stage.back : .normal
    }

    func coverChanged(_ isCovering: Bool) {
        self.isCovering = isCovering
        main?.level = level
        settings?.level = level
        if NSColorPanel.sharedColorPanelExists {
            NSColorPanel.shared.level = isCovering ? NSWindow.Level(rawValue: level.rawValue + 1) : .floating
        }
    }

    /// The Inkwell window is drawn in your ink and paper, so its title bar has to match.
    private func matchPaper() {
        let paper = model.settings.paper
        main?.appearance = paper == .matchSystem ? nil : NSAppearance(named: paper.isDark(systemIsDark: false) ? .darkAqua : .aqua)
    }

    /// AppKit puts these buttons back whenever it lays out the title bar.
    func windowDidResize(_ notification: Notification) { lineUpButtons() }
    func windowDidUpdate(_ notification: Notification) { lineUpButtons() }

    /// Keeps the close, minimise and zoom buttons level with the tabs, which are taller than a
    /// title bar. A toolbar would do that too, but it takes the clicks meant for the tabs.
    private func lineUpButtons() {
        guard let main else { return }
        let centre = MainScreen.stripHeight - MainScreen.tabHeight / 2
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = main.standardWindowButton(kind), let bar = button.superview else { continue }
            let fromTop = min(centre, bar.bounds.height - button.frame.height / 2) // Never outside the title bar.
            let y = (bar.isFlipped ? fromTop : bar.bounds.height - fromTop) - button.frame.height / 2
            if abs(button.frame.origin.y - y) > 0.25 { button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y)) }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // The colour panel opens at an ordinary level, which would leave it behind the cover.
        guard isCovering, NSColorPanel.sharedColorPanelExists, NSColorPanel.shared.isVisible else { return }
        NSColorPanel.shared.level = NSWindow.Level(rawValue: level.rawValue + 1)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Finish whatever is being typed, then let go of the contents, so nothing keeps
        // drawing behind a closed window.
        window.makeFirstResponder(nil)
        if window === main { main = nil }
        if window === settings {
            settings = nil
            model.shortcutsArePaused = false
        }
        DispatchQueue.main.async { [didClose] in didClose() }
    }
}
