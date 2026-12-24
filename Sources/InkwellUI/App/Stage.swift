import AppKit

/// How high the app's windows sit.
@MainActor
enum Stage {
    /// Set INKWELL_STAY_BEHIND=1 to try the app out while you're working: every window opens
    /// behind the ones you have, lets clicks through and never takes the keyboard.
    static let staysBehind = ProcessInfo.processInfo.environment["INKWELL_STAY_BEHIND"] == "1"

    /// An app that can't be activated can't take the keyboard either.
    static var policy: NSApplication.ActivationPolicy { staysBehind ? .prohibited : .accessory }

    /// Just above the menu bar and Dock. Kept no higher, so system alerts still show.
    static var front: NSWindow.Level { staysBehind ? back : NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) }

    /// Under every ordinary window, but over the desktop and its icons. Two down, which leaves
    /// room for a window that has to sit above the timer and still behind yours.
    static let back = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2)
}
