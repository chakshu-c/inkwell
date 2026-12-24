import AppKit
import SwiftUI

/// A window that floats above every app, on every Space, without taking over from the app
/// you're in.
class FloatingPanel: NSPanel {
    /// How solid it is once it has faded in.
    var restingAlpha: CGFloat { 1 }

    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Stage.front
        settle(onEverySpace: true, overFullScreen: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // The app is hardly ever the active one, and its tooltips are still wanted.
        allowsToolTipsWhenApplicationIsInactive = true
        if Stage.staysBehind { ignoresMouseEvents = true }
    }

    /// While it's being tried out behind your windows, a click goes to whatever is under it.
    override var ignoresMouseEvents: Bool {
        get { super.ignoresMouseEvents }
        set { super.ignoresMouseEvents = newValue || Stage.staysBehind }
    }

    /// Which Spaces it's on. Either way it keeps out of Mission Control's way.
    func settle(onEverySpace: Bool, overFullScreen: Bool) {
        var behaviour: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, overFullScreen ? .fullScreenAuxiliary : .fullScreenNone]
        if onEverySpace { behaviour.insert(.canJoinAllSpaces) }
        if overFullScreen { behaviour.insert(.canJoinAllApplications) }
        if behaviour != collectionBehavior { collectionBehavior = behaviour }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// macOS can hold on to a closed window for a while. Without its contents, it doesn't go
    /// on drawing the timer where nobody can see it.
    override func close() {
        super.close()
        contentView?.subviews.forEach { $0.removeFromSuperview() }
        contentView = nil
    }

    /// AppKit would otherwise nudge the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Notices the pointer coming and going, even while another app is in front.
class HoverView: NSView {
    var onHover: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// SwiftUI contents that react to the first click, in a window that never becomes active.
final class ClickableHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
