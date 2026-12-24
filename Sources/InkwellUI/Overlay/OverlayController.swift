import AppKit
import QuartzCore
import SwiftUI

/// Puts the timer on your displays, above everything else and on every Space, and moves it
/// between mini, see-through and full screen.
@MainActor
final class OverlayController {
    private struct Layout: Equatable {
        var presence: Presence
        var screens: [NSRect]
    }

    private let model: AppModel
    private(set) var panels: [OverlayPanel] = []
    private(set) var mini: MiniPanel?
    private var layout: Layout?
    private var stirredAt = Date.distantPast
    /// Tells other windows whether they need to rise above the cover.
    var coverChanged: (Bool) -> Void = { _ in }

    var isCovering: Bool { layout?.presence == .cover }

    init(model: AppModel) { self.model = model }

    /// Shows, hides or changes the form of the timer, whichever is needed.
    func update() {
        let values = model.settings.values
        let screens = values.displays == .all ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        let wanted = model.isShowing ? Layout(presence: model.presence, screens: screens.map(\.frame)) : nil
        guard wanted != layout else {
            mini?.refresh()
            return
        }

        let before = layout?.presence
        let (oldPanels, oldMini) = (panels, mini)
        layout = wanted
        switch wanted?.presence {
        case .mini:
            panels = []
            mini = oldMini ?? MiniPanel(model: model)
            mini?.refresh()
        case .cover, .seeThrough:
            panels = screens.map { OverlayPanel(screen: $0, covers: isCovering, model: model) }
            mini = nil
        case nil:
            panels = []
            mini = nil
        }
        redraw()
        coverChanged(isCovering)

        let motion = InkMotion.current(values)
        if before == .mini, let mini, mini === oldMini {
            return // Only the displays changed, and it has already followed them.
        } else if before == .cover, let mini, motion.stretch > 0 {
            fold(oldPanels, into: mini, over: 0.42 * motion.stretch)
        } else if isCovering, let oldMini, motion.stretch > 0 {
            unfold(panels, from: oldMini, over: 0.42 * motion.stretch)
        } else {
            let arriving: [FloatingPanel] = panels + [mini].compactMap { $0 }
            let leaving: [FloatingPanel] = oldPanels + [oldMini].compactMap { $0 }
            let onlyScreensMoved = before != nil && before == wanted?.presence
            fade(in: arriving, out: leaving, over: onlyScreensMoved ? 0 : 0.2 * motion.stretch)
        }
        if isCovering { focusCover() } else { handBackKeyboard() }
    }

    /// Brings what's on screen up to date with the timer. Parts that haven't changed are
    /// left alone, so this costs next to nothing to call.
    func redraw() {
        guard layout != nil else { return }
        let state = model.faceState, motion = InkMotion.current(model.settings.values)
        let isStirred = model.disturbedAt != stirredAt
        stirredAt = model.disturbedAt
        mini?.show(state, motion, stirs: isStirred)
        panels.forEach { $0.show(state, motion, stirs: isStirred) }
    }

    /// There's something to tell you. The cover says it for itself.
    func speakUp() { mini?.speakUp() }

    // MARK: Moving between forms

    private func fade(in arriving: [FloatingPanel], out leaving: [FloatingPanel], over duration: TimeInterval) {
        for panel in arriving {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            arriving.forEach { $0.animator().alphaValue = $0.restingAlpha }
            leaving.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: {
            MainActor.assumeIsolated {
                leaving.forEach { $0.close() }
                arriving.forEach { ($0 as? MiniPanel)?.hasArrived = true }
            }
        }
    }

    /// The whole screen shrinks into the corner and lands as the mini timer.
    private func fold(_ covers: [OverlayPanel], into mini: MiniPanel, over duration: TimeInterval) {
        let landing = covers.filter { $0.frame.intersects(mini.frame) }
        mini.alphaValue = 0
        mini.orderFrontRegardless()
        for cover in landing {
            cover.ignoresMouseEvents = true
            cover.fold(to: mini.frame, radius: mini.cornerRadius, over: duration) { cover.close() }
        }
        fade(in: [], out: covers.filter { !landing.contains($0) }, over: duration)
        // By now the cover is nearly the size and shape of the timer, so the two can trade places.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration * 0.66) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration * 0.3
                mini.animator().alphaValue = mini.restingAlpha
            } completionHandler: {
                MainActor.assumeIsolated { mini.hasArrived = true }
            }
        }
    }

    /// The mini timer grows out of its corner until it covers the screen.
    private func unfold(_ covers: [OverlayPanel], from mini: MiniPanel, over duration: TimeInterval) {
        let growing = covers.filter { $0.frame.intersects(mini.frame) }
        for cover in growing {
            cover.unfold(from: mini.frame, radius: mini.cornerRadius, over: duration)
            cover.orderFrontRegardless()
        }
        fade(in: covers.filter { !growing.contains($0) }, out: [mini], over: duration * 0.3)
    }

    // MARK: The keyboard

    /// Gives the cover the keyboard, so Space and Esc work without a click.
    func focusCover() {
        guard isCovering, !Stage.staysBehind else { return }
        let current = NSScreen.main?.frame
        (panels.first { $0.frame == current } ?? panels.first)?.makeKey()
    }

    /// Opening Inkwell or its windows makes it the active app. Once there is nothing left to
    /// type into, hand over to the app you were in, so you can carry on without a click.
    func handBackKeyboard() {
        guard NSApp.isActive, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        // Inkwell has no menu bar of its own, so this is still the app you came from.
        guard let app = NSWorkspace.shared.menuBarOwningApplication, app != .current else { return }
        NSApp.yieldActivation(to: app)
        app.activate(from: .current)
    }
}

/// Fills a display, either covering it or tinting it.
final class OverlayPanel: FloatingPanel {
    private let model: AppModel
    private let covers: Bool
    private let cover: CoverWell?
    private let tint: TintWell?
    private let wakefulness: Wakefulness
    /// Everything that shrinks together.
    private let picture = NSView()
    /// When the cover appears by itself you may be mid-sentence in another app. Swallow
    /// those keystrokes instead of letting them pause the timer.
    private let listensFrom = Date().addingTimeInterval(1)
    private let openedByYou: Bool

    init(screen: NSScreen, covers: Bool, model: AppModel) {
        self.model = model
        self.covers = covers
        openedByYou = NSApp.currentEvent.map { [.leftMouseUp, .leftMouseDown, .keyDown].contains($0.type) } ?? false
        wakefulness = Wakefulness(model: model)
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        let topInset = max(screen.safeAreaInsets.top, covers ? 0 : menuBar)
        cover = covers ? CoverWell(topInset: topInset) : nil
        tint = covers ? nil : TintWell(topInset: topInset)
        super.init(frame: screen.frame)

        acceptsMouseMovedEvents = covers
        // This is what lets you click and type in whatever is underneath.
        ignoresMouseEvents = !covers
        title = "Inkwell timer"

        // The picture sits inside a plain view that clips it while it folds.
        let stage = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        stage.wantsLayer = true
        picture.wantsLayer = true
        picture.frame = stage.bounds
        picture.autoresizingMask = [.width, .height]
        stage.addSubview(picture)
        for well in [cover, tint].compactMap({ $0 as WellView? }) {
            well.frame = picture.bounds
            well.autoresizingMask = [.width, .height]
            well.appearanceChanged = { [weak model] in model?.faceChanged() }
            picture.addSubview(well)
        }
        if covers {
            let controls = NSHostingView(rootView: CoverControls(model: model, wakefulness: wakefulness))
            controls.safeAreaRegions = []
            controls.sizingOptions = []
            controls.frame = NSRect(x: 0, y: 0, width: picture.bounds.width, height: min(360, picture.bounds.height))
            controls.autoresizingMask = [.width, .maxYMargin]
            picture.addSubview(controls)
        }
        contentView = stage
        setFrame(screen.frame, display: false)
    }

    /// Strength is a matter for the whole window, so the ink and the paper fade as one.
    override var restingAlpha: CGFloat { covers ? model.settings.values.coverStrength : 1 }
    override var canBecomeKey: Bool { covers && !Stage.staysBehind }

    func show(_ state: FaceState, _ motion: InkMotion, stirs: Bool) {
        let style = model.faceStyle(systemIsDark: (cover ?? tint)?.isDark ?? false)
        cover?.show(state, style, motion: motion)
        tint?.show(state, style, motion: motion)
        if stirs {
            (cover ?? tint)?.stir(motion)
            wakefulness.wake()
        }
        if isVisible, contentView?.layer?.animation(forKey: "bounds") == nil, alphaValue != restingAlpha { alphaValue = restingAlpha }
    }

    override func sendEvent(_ event: NSEvent) {
        if [.mouseMoved, .leftMouseDown, .keyDown].contains(event.type) {
            wakefulness.pointerMoved(to: event.locationInWindow, isClick: event.type != .mouseMoved)
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        guard openedByYou || Date() >= listensFrom, !event.isARepeat else { return }
        switch event.keyCode {
        case 49, 36, 76: model.toggleTimer() // Space, Return, Enter
        case 53: escape()
        default: break
        }
    }

    private func escape() {
        switch model.settings.values.escape {
        case .mini: model.show(as: .mini)
        case .hide: model.hideOverlay()
        case .nothing: break
        }
    }

    override func performClose(_ sender: Any?) { model.hideOverlay() }

    override func close() {
        wakefulness.stop()
        super.close()
    }

    // MARK: Folding

    func fold(to target: NSRect, radius: CGFloat, over duration: TimeInterval, then finish: @escaping @MainActor () -> Void) {
        move(between: target, radius: radius, isFolding: true, over: duration, then: finish)
    }

    func unfold(from target: NSRect, radius: CGFloat, over duration: TimeInterval) {
        move(between: target, radius: radius, isFolding: false, over: duration) { [weak self] in
            self?.contentView?.layer?.masksToBounds = false
        }
    }

    /// The picture shrinks to the height of the mini timer while its sides close in. The ink
    /// stays at the same level and the number stays in the middle the whole way. Core
    /// Animation does it all, so it stays smooth while the next window is being made.
    private func move(between target: NSRect, radius: CGFloat, isFolding: Bool, over duration: TimeInterval, then finish: @escaping @MainActor () -> Void) {
        contentView?.layoutSubtreeIfNeeded()
        guard let stage = contentView?.layer, let picture = picture.layer else { return finish() }
        let whole = stage.bounds
        let small = target.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let scale = small.height / whole.height

        // Moves the middle of the picture to the middle of the timer, wherever the layers'
        // own anchors happen to be.
        func position(of layer: CALayer, in rect: CGRect) -> CGPoint {
            CGPoint(x: rect.minX + layer.anchorPoint.x * rect.width, y: rect.minY + layer.anchorPoint.y * rect.height)
        }
        let anchor = CGPoint(x: picture.anchorPoint.x * picture.bounds.width, y: picture.anchorPoint.y * picture.bounds.height)
        let shrunk = CATransform3DScale(CATransform3DMakeTranslation(
            small.midX - picture.position.x - scale * (picture.bounds.width / 2 - anchor.x),
            small.midY - picture.position.y - scale * (picture.bounds.height / 2 - anchor.y), 0
        ), scale, scale, 1)

        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(finish) }
        stage.masksToBounds = true
        func animate(_ layer: CALayer, _ key: String, _ whenOpen: Any, _ whenClosed: Any) {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = isFolding ? whenOpen : whenClosed
            animation.toValue = isFolding ? whenClosed : whenOpen
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.12, 1)
            // Stay folded until the window has gone.
            animation.fillMode = .both
            animation.isRemovedOnCompletion = !isFolding
            layer.add(animation, forKey: key)
        }
        // A window onto the picture that closes in around the timer.
        animate(stage, "bounds", whole, small)
        animate(stage, "position", position(of: stage, in: whole), position(of: stage, in: small))
        animate(stage, "cornerRadius", 0, radius)
        animate(picture, "transform", CATransform3DIdentity, shrunk)
        CATransaction.commit()
    }
}
