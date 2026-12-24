import AppKit
import InkwellCore
import SwiftUI

/// The small timer in the corner. Click it, drag it, or point at it to open its controls.
final class MiniPanel: FloatingPanel {
    private let model: AppModel
    private let well = MiniWell()
    let surface = MiniSurface()
    let plate: MiniPlatePanel
    private let timerMenu: TimerMenu

    private var isPointedAt = false
    /// The controls opened by themselves because the timer has something to tell you.
    private var isSpeakingUp = false
    private var isDragging = false
    /// It has faded so you can get at what's underneath.
    private var isSteppingAside = false
    private var wasWaiting = false
    private var wasAsking = false
    /// Its opacity is its own again once it has faded in.
    var hasArrived = false { didSet { alphaValue = restingAlpha } }
    private var opening: Task<Void, Never>?
    private var quieting: Task<Void, Never>?
    private var watching: Timer?

    init(model: AppModel) {
        self.model = model
        plate = MiniPlatePanel(model: model)
        timerMenu = TimerMenu(model: model)
        super.init(frame: .zero)
        title = "Inkwell mini timer"

        well.autoresizingMask = [.width, .height]
        surface.addSubview(well)
        contentView = surface

        surface.contextMenu = timerMenu.menu
        surface.onClick = { [weak self] withOption in
            guard let self else { return }
            model.perform(withOption ? values.miniOptionClick : values.miniClick)
        }
        surface.onHover = { [weak self] in self?.pointerMoved(isInside: $0) }
        surface.onDragStart = { [weak self] in self?.dragStarted() }
        surface.onDrop = { [weak self] in self?.dropped() }
        plate.onHover = { [weak self] in self?.pointerMoved(isInside: $0) }
        plate.onResize = { [weak self] in self?.placePlate() }
        plate.onKeyboardLost = { [weak self] in self?.updatePlate() }
        well.appearanceChanged = { [weak model] in model?.faceChanged() }
    }

    private var values: Preferences { model.settings.values }

    override var restingAlpha: CGFloat {
        if isSteppingAside { return 0.12 }
        return isPointedAt || isSpeakingUp || isDragging ? 1 : values.miniOpacity
    }

    var cornerRadius: CGFloat { MiniShape(size: MiniShape.size(values), preferences: values).radius }

    private var home: NSScreen? { NSScreen.holding(values.miniPlace) }

    /// Follows the settings, the displays and the timer.
    func refresh() {
        guard !isDragging, let area = home?.miniArea else { return }
        let values = values
        level = values.miniLayer == .back ? Stage.back : Stage.front
        settle(onEverySpace: values.miniOnEverySpace, overFullScreen: values.miniOverFullScreen)
        surface.isLocked = values.miniIsLocked
        let wanted = values.miniPlace.frame(size: MiniShape.size(values), in: area)
        if frame != wanted {
            setFrame(wanted, display: true)
            placePlate()
        }
        hasShadow = values.miniHasShadow

        let isWaiting = model.isWaitingForYou, isAsking = model.question != nil
        if isWaiting, !wasWaiting, values.opensControlsAtEnd { speakUp() }
        if !isWaiting, wasWaiting, model.review == nil { isSpeakingUp = false }
        if wasAsking, !isAsking {
            // You've answered. Close up, so the keyboard goes back to the app you were in.
            isPointedAt = false
            if !isWaiting, model.review == nil { isSpeakingUp = false }
            plate.letGoOfKeyboard()
        }
        (wasWaiting, wasAsking) = (isWaiting, isAsking)
        updatePlate()
        if isAsking { plate.takeKeyboard() }
    }

    func show(_ state: FaceState, _ motion: InkMotion, stirs: Bool) {
        well.show(state, model.faceStyle(systemIsDark: well.isDark), motion: motion)
        if stirs { well.stir(motion) }
        surface.setAccessibilityLabel([state.aim, state.title].filter { !$0.isEmpty }.joined(separator: ", "))
        surface.setAccessibilityValue(state.spokenTime)
        surface.setAccessibilityHelp(values.miniClick.name)
        // Its outline may have changed along with its look.
        let shape = "\(frame.size) \(cornerRadius)"
        if hasShadow, shape != shadowShape { DispatchQueue.main.async { [weak self] in self?.invalidateShadow() } }
        shadowShape = shape
    }

    private var shadowShape = ""

    /// Opens the controls without being asked. They stay if the timer needs you, and otherwise
    /// go away again after a few seconds.
    func speakUp() {
        isSpeakingUp = true
        updatePlate()
        quieting?.cancel()
        quieting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, let self, !needsYou else { return }
            isSpeakingUp = false
            updatePlate()
        }
    }

    private var needsYou: Bool { model.isWaitingForYou || model.review != nil || model.engine.overtime != nil }

    private func pointerMoved(isInside: Bool) {
        if isInside { model.noticed() }
        if values.miniPointing == .stepAside, !NSEvent.modifierFlags.contains(.option), !needsYou, model.question == nil {
            if isInside { stepAside() }
            return
        }
        opening?.cancel()
        // Going away takes a little longer, to let the pointer cross the gap to the controls.
        let wait = isInside ? values.miniOpensAfter : 0.25
        opening = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self else { return }
            isPointedAt = isInside
            // You've seen it, unless it's a question that wants an answer.
            if !isInside, model.review == nil { isSpeakingUp = false }
            updatePlate()
        }
    }

    /// Fades and lets clicks through until the pointer has gone.
    private func stepAside() {
        guard !isSteppingAside else { return }
        isSteppingAside = true
        ignoresMouseEvents = true
        updatePlate()
        watching = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                guard !self.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) else { return }
                timer.invalidate()
                self.isSteppingAside = false
                self.ignoresMouseEvents = false
                self.updatePlate()
            }
        }
    }

    private func updatePlate() {
        if hasArrived, alphaValue != restingAlpha {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                animator().alphaValue = restingAlpha
            }
        }
        let isOut = isVisible && !isDragging && !isSteppingAside
        let wantsControls = isOut && (model.question != nil || isSpeakingUp || plate.isKeyWindow || (isPointedAt && values.miniPointing == .controls))
        let wantsLabel = isOut && !wantsControls && values.aimLabel == .always && !values.aim.isEmpty && model.engine.status != .ready && !model.engine.phase.isBreak
        if wantsControls || wantsLabel {
            plate.form.isLabel = !wantsControls
            if !plate.isWanted { placePlate() }
        }
        plate.isWanted = wantsControls || wantsLabel
    }

    /// Beside the timer, on whichever side has more room.
    private func placePlate() {
        guard let area = (screen ?? home)?.miniArea else { return }
        let size = plate.contentSize
        let gap = 8.0
        let x = frame.midX < area.midX ? frame.maxX + gap : frame.minX - gap - size.width
        let y = min(max(frame.midY - size.height / 2, area.minY + 6), area.maxY - size.height - 6)
        let wanted = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        guard plate.frame != wanted else { return }
        plate.setFrame(wanted, display: true)
        plate.invalidateShadow()
    }

    private func dragStarted() {
        isDragging = true
        updatePlate()
    }

    private func dropped() {
        isDragging = false
        // The display it was dropped on is the one under its middle.
        let middle = NSPoint(x: frame.midX, y: frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(middle) }) ?? home else { return }
        let place = MiniPlace.dropped(at: frame, in: screen.miniArea, display: screen.lastingID, snaps: values.miniSnaps)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().setFrame(place.frame(size: frame.size, in: screen.miniArea), display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.model.settings.miniPlace = place }
        }
        updatePlate()
    }

    override func close() {
        opening?.cancel()
        quieting?.cancel()
        watching?.invalidate()
        plate.close()
        super.close()
    }
}

/// Tells a click on the mini timer from a drag.
final class MiniSurface: HoverView {
    var onClick: (_ withOption: Bool) -> Void = { _ in }
    var onDragStart: () -> Void = {}
    var onDrop: () -> Void = {}
    var contextMenu: NSMenu?
    /// Stays where it is.
    var isLocked = false
    /// The pointer on the screen. The window moves along with it, so measuring inside the
    /// window would make it shake.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    private var grab: (pointer: NSPoint, origin: NSPoint)?
    private var isDragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func accessibilityPerformPress() -> Bool {
        onClick(false)
        return true
    }

    /// The drawing inside has nothing to press, so take every click here.
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.modifierFlags.contains(.control) { return openMenu(event) }
        grab = (pointer(), window.frame.origin)
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let grab, !isLocked else { return }
        let now = pointer()
        let (across, up) = (now.x - grab.pointer.x, now.y - grab.pointer.y)
        if !isDragging {
            guard hypot(across, up) > 4 else { return } // A click is rarely perfectly still.
            isDragging = true
            onDragStart()
        }
        window.setFrameOrigin(NSPoint(x: grab.origin.x + across, y: grab.origin.y + up))
    }

    override func mouseUp(with event: NSEvent) {
        guard grab != nil else { return }
        grab = nil
        if isDragging { onDrop() } else { onClick(event.modifierFlags.contains(.option)) }
    }

    override func rightMouseDown(with event: NSEvent) { openMenu(event) }

    private func openMenu(_ event: NSEvent) {
        if let contextMenu { NSMenu.popUpContextMenu(contextMenu, with: event, for: self) }
    }
}

/// The window the controls live in, always exactly as big as what's in it.
final class MiniPlatePanel: FloatingPanel {
    var onHover: (Bool) -> Void = { _ in }
    var onResize: () -> Void = {}
    var onKeyboardLost: () -> Void = {}
    let form = MiniPlateForm()
    private(set) var contentSize = NSSize(width: 336, height: 92)

    var isWanted = false {
        didSet {
            guard isWanted != oldValue else { return }
            if isWanted { orderFrontRegardless() }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = isWanted ? 0.08 : 0.12
                animator().alphaValue = isWanted ? 1 : 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated { if self?.isWanted == false { self?.orderOut(nil) } }
            }
        }
    }

    init(model: AppModel) {
        super.init(frame: NSRect(origin: .zero, size: contentSize))
        hasShadow = true
        alphaValue = 0
        title = "Inkwell mini timer controls"
        // Clicking a button leaves the keyboard with the app you're in. Only the field takes it.
        becomesKeyOnlyIfNeeded = true

        let host = ClickableHost(rootView: MiniPlate(model: model, form: form) { [weak self] size in
            self?.contentSize = size
            self?.onResize()
        })
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        let hover = HoverView(frame: NSRect(origin: .zero, size: contentSize))
        host.frame = hover.bounds
        hover.onHover = { [weak self] in self?.onHover($0) }
        hover.addSubview(host)
        contentView = hover
    }

    override var canBecomeKey: Bool { !Stage.staysBehind }

    func takeKeyboard() {
        if !isKeyWindow, canBecomeKey { makeKeyAndOrderFront(nil) }
    }

    /// The app you're in gets the keyboard back when this window goes away.
    func letGoOfKeyboard() {
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        orderOut(nil)
        alphaValue = 0
        isWanted = false
    }

    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in self?.onKeyboardLost() }
    }
}
