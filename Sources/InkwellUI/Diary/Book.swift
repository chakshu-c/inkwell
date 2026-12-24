import AppKit
import SwiftUI

/// The diary as an open book. It keeps a few real pages ready, and turns them with `Leaf`.
///
/// Pages are numbered from 0. Even ones are on the left, so an opening, the two pages you
/// see at once, is pages 2n and 2n + 1. Sheet n lies between opening n and the next.
@MainActor
final class Book: NSView {
    private(set) var opening = 0
    private(set) var pages: [BookPage] = []
    private var style: DiaryStyle?
    private var actions = DiaryActions()
    private var turnStyle = PageTurn.paper
    private var motion = InkMotion()
    /// Called when you're at another opening, or the number of them has changed.
    var moved: () -> Void = {}
    /// Called as a page starts to turn.
    var rustles: () -> Void = {}

    private let board = LayerView(), paper = LayerView(), air = LayerView()
    private let cover = CALayer(), spine = CAGradientLayer(), leftEdges = CAShapeLayer(), rightEdges = CAShapeLayer()
    private let ribbonTail = CAShapeLayer(), ribbon = CALayer()
    private let shadows = CALayer(), stage = CALayer()

    private var hosts: [Int: PageHost] = [:]
    private var leaves: [Int: Leaf] = [:]
    private var pageSize = CGSize.zero
    /// The two pages together, in this view's own coordinates.
    private var spread = CGRect.zero

    private var grab: (sheet: Int, isForward: Bool, start: CGPoint, last: CGPoint, speed: CGFloat, moved: Bool)?
    private var swipe: (sheet: Int, isForward: Bool, distance: CGFloat, speed: CGFloat)?
    private var swipeIsIgnored = false
    private var scrollMonitor: Any?

    var openings: Int { max(1, pages.count / 2) }
    private var lastOpening: Int { openings - 1 }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        [board, paper, air].forEach(addSubview)
        for layer in [cover, spine, leftEdges, rightEdges, ribbonTail] as [CALayer] { board.layer?.addSublayer(layer) }
        paper.layer?.masksToBounds = true
        air.layer?.addSublayer(ribbon)
        air.layer?.addSublayer(shadows)
        air.layer?.addSublayer(stage)
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 3000
        stage.sublayerTransform = perspective
        paper.passesClicks = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    // MARK: What's in it

    func show(_ pages: [BookPage], _ style: DiaryStyle, _ actions: DiaryActions, turn turnStyle: PageTurn, motion: InkMotion) {
        self.actions = actions
        self.turnStyle = motion.stretch == 0 && turnStyle != .jump ? .jump : turnStyle
        self.motion = motion
        guard pages != self.pages || style != self.style else { return }
        let isFirst = self.pages.isEmpty, wasLast = opening == lastOpening
        let day = isFirst ? nil : dayShown
        let countChanged = pages.count != self.pages.count
        let looksDifferent = style.theme != self.style?.theme || style.cover != self.style?.cover
        self.pages = pages
        self.style = style
        if countChanged {
            // Keep the same day in front of you. The last opening stays the last.
            land()
            hosts.values.forEach { $0.removeFromSuperview() }
            hosts = [:]
            opening = wasLast ? lastOpening : day.flatMap(openingHolding) ?? min(opening, lastOpening)
        } else {
            hosts.forEach { $1.rootView = view(for: $0) }
        }
        if countChanged || looksDifferent { dressBoard() }
        settle()
        if countChanged { moved() }
    }

    /// The day on the right-hand page, or on the left if there's none there.
    var dayShown: Date? { day(at: 2 * opening + 1) ?? day(at: 2 * opening) }

    func day(at page: Int) -> Date? {
        guard pages.indices.contains(page), case .day(let day) = pages[page] else { return nil }
        return day.day
    }

    /// The opening with this day on it, or the nearest one after it.
    func openingHolding(_ day: Date) -> Int? {
        pages.indices.first { (self.day(at: $0) ?? .distantPast) >= day }.map { $0 / 2 }
    }

    private func view(for page: Int) -> BookPageView {
        BookPageView(page: pages[page], isLeft: page.isMultiple(of: 2), style: style!, actions: actions)
    }

    /// The real page, made ready the first time it's asked for.
    private func host(_ page: Int) -> PageHost? {
        guard pages.indices.contains(page), style != nil, pageSize.width > 0 else { return nil }
        if let host = hosts[page] { return host }
        let host = PageHost(rootView: view(for: page))
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.isHidden = true
        host.frame = frame(of: page)
        hosts[page] = host
        paper.addSubview(host)
        return host
    }

    private func frame(of page: Int) -> CGRect {
        CGRect(origin: CGPoint(x: page.isMultiple(of: 2) ? 0 : pageSize.width, y: 0), size: pageSize)
    }

    private func picture(of page: Int) -> CGImage? {
        guard let host = host(page) else { return nil }
        let wasHidden = host.isHidden
        host.isHidden = false
        defer { host.isHidden = wasHidden }
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    /// Which pages lie at the bottom, under anything in the air.
    private func lay(left: Int?, right: Int?) {
        for page in [left, right].compactMap({ $0 }) {
            guard let host = host(page) else { continue }
            for (other, view) in hosts where other != page && other % 2 == page % 2 && !view.isHidden { view.isHidden = true }
            host.isHidden = false
        }
        ribbon.isHidden = right != 2 * lastOpening + 1
    }

    // MARK: Turning

    /// Turns one or more pages: forwards for a positive number, backwards for a negative one.
    func turn(_ count: Int) { go(to: opening + count) }

    func go(to target: Int) {
        let target = min(max(target, 0), lastOpening)
        guard target != opening, style != nil, leaves.count < 9 else { return }
        window?.makeFirstResponder(self)
        rustles()
        let isForward = target > opening
        switch turnStyle {
        case .jump:
            land()
            opening = target
            settle()
        case .slide:
            land()
            opening = target
            let push = CATransition()
            push.type = .push
            push.subtype = isForward ? .fromRight : .fromLeft
            push.duration = 0.34 * motion.stretch
            push.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            paper.layer?.add(push, forKey: "slide")
            settle()
        case .paper:
            // Going far, let a handful of sheets go by rather than all of them.
            let sheets = isForward ? Array(opening..<target) : Array(target..<opening).reversed()
            let shown = sheets.count <= 5 ? sheets : [sheets[0], sheets[sheets.count / 4], sheets[sheets.count / 2], sheets[sheets.count * 3 / 4], sheets[sheets.count - 1]]
            let isRiffle = shown.count > 1
            for (order, sheet) in shown.enumerated() {
                let isEnd = !isRiffle || order == 0 || order == shown.count - 1
                let leaf = leaf(sheet, isForward: isForward, isBlank: !isEnd)
                let wait = 0.07 * Double(order) * motion.stretch
                if wait == 0 { send(leaf, sheet, left: isForward) } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.send(leaf, sheet, left: isForward) }
                }
            }
            opening = target
            layUnder(isForward: isForward)
            moved()
            return
        }
        moved()
    }

    /// The page that comes into view as a sheet lifts off it.
    private func layUnder(isForward: Bool) {
        if isForward { lay(left: nil, right: 2 * opening + 1) } else { lay(left: 2 * opening, right: nil) }
    }

    /// The sheet, in the air already or newly picked up from its side.
    private func leaf(_ sheet: Int, isForward: Bool, isBlank: Bool = false) -> Leaf {
        if let leaf = leaves[sheet] { return leaf }
        let front = isBlank ? nil : picture(of: 2 * sheet + 1), back = isBlank ? nil : picture(of: 2 * sheet + 2)
        let paper = style?.theme.plate.cgColor ?? .white
        let leaf = Leaf(front: front, back: back, size: pageSize, paper: paper, turn: isForward ? 0 : 1)
        InkBody.still {
            leaf.layer.position = CGPoint(x: pageSize.width, y: 0)
            stage.addSublayer(leaf.layer)
            shadows.addSublayer(leaf.shadows)
        }
        leaves[sheet] = leaf
        return leaf
    }

    private func send(_ leaf: Leaf, _ sheet: Int, left: Bool, speed: Double = 1) {
        guard leaves[sheet] === leaf else { return }
        let target = left ? 1.0 : 0
        let distance = abs(target - leaf.turn)
        let duration = max(0.12, 0.62 * motion.stretch * pow(distance, 0.7) / speed)
        leaf.travel(to: target, over: duration) { [weak self] in self?.landed(sheet) }
    }

    /// Once everything has come down, the real pages take over from the pictures. Until then
    /// a sheet that has landed stays, but anything it covers can go.
    private func landed(_ sheet: Int) {
        if leaves.values.allSatisfy({ !$0.isMoving && ($0.turn == 0 || $0.turn == 1) }) { return settle() }
        guard let turn = leaves[sheet]?.turn else { return }
        for (other, leaf) in leaves where !leaf.isMoving && leaf.turn == turn && (turn == 1 ? other < sheet : other > sheet) { drop(other) }
    }

    private func drop(_ sheet: Int) {
        guard let leaf = leaves.removeValue(forKey: sheet) else { return }
        leaf.layer.removeFromSuperlayer()
        leaf.shadows.removeFromSuperlayer()
    }

    /// Everything down at once.
    private func land() {
        InkBody.still { leaves.keys.forEach(drop) }
        grab = nil
        swipe = nil
    }

    /// The book lies open and still. Gets the pages before and after it ready, so the next
    /// turn can start straight away.
    private func settle() {
        guard pageSize.width > 0, style != nil else { return }
        InkBody.still {
            lay(left: 2 * opening, right: 2 * opening + 1)
            leaves.keys.forEach(drop)
            drawEdges()
        }
        let near = (2 * opening - 2)...(2 * opening + 3)
        for (page, host) in hosts where !near.contains(page) {
            host.removeFromSuperview()
            hosts[page] = nil
        }
        let here = opening
        for page in near where hosts[page] == nil && pages.indices.contains(page) {
            DispatchQueue.main.async { [weak self] in
                guard let self, opening == here else { return }
                host(page)?.layoutSubtreeIfNeeded()
            }
        }
        window?.invalidateCursorRects(for: self)
    }

    // MARK: The book itself

    override func layout() {
        super.layout()
        let size = bounds.size
        for view in [board, air] { view.frame = bounds }
        // Pages are a little taller than wide, and never so big that a line is hard to follow.
        let height = min(size.height - 70, 780)
        let width = min((size.width - 88) / 2, height * 0.80, 560)
        let page = CGSize(width: max(200, width).rounded(), height: max(200, height).rounded())
        let origin = CGPoint(x: (size.width / 2 - page.width).rounded(), y: ((size.height - page.height) / 2 - 5).rounded())
        let whole = CGRect(origin: origin, size: CGSize(width: page.width * 2, height: page.height))
        guard whole != spread else { return }
        let isResized = page != pageSize
        spread = whole
        pageSize = page
        InkBody.still {
            paper.frame = whole
            shadows.frame = whole
            stage.frame = whole
            shadows.masksToBounds = true
        }
        if isResized {
            land()
            hosts.forEach { $1.frame = frame(of: $0) }
        }
        dressBoard()
        settle()
    }

    private func dressBoard() {
        guard let style, spread.width > 0 else { return }
        let theme = style.theme, color = OKLCH(style.cover)
        InkBody.still {
            let edge = 11.0
            cover.frame = spread.insetBy(dx: -edge - 6, dy: -edge)
            cover.cornerRadius = 10
            cover.backgroundColor = style.cover.cgColor
            cover.borderWidth = 1
            cover.borderColor = OKLCH(color.lightness * 0.72, color.chroma, color.hue).rgb.cgColor
            cover.shadowColor = .black
            cover.shadowOpacity = theme.isDark ? 0.5 : 0.24
            cover.shadowRadius = 13
            cover.shadowOffset = CGSize(width: 0, height: 7)
            cover.shadowPath = CGPath(roundedRect: cover.bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
            let dark = CGColor(gray: 0, alpha: 0.35), clear = CGColor(gray: 0, alpha: 0)
            spine.frame = CGRect(x: spread.midX - 20, y: cover.frame.minY + 1, width: 40, height: cover.frame.height - 2)
            spine.colors = [clear, dark, dark, clear]
            spine.locations = [0, 0.42, 0.58, 1]
            spine.startPoint = CGPoint(x: 0, y: 0.5)
            spine.endPoint = CGPoint(x: 1, y: 0.5)

            let base = OKLCH(theme.plate)
            for edges in [leftEdges, rightEdges] {
                edges.fillColor = OKLCH(base.lightness - (theme.isDark ? 0.05 : 0.07), base.chroma, base.hue).rgb.cgColor
                edges.strokeColor = OKLCH(base.lightness - (theme.isDark ? 0.12 : 0.17), base.chroma, base.hue).rgb.cgColor
                edges.lineWidth = 0.5
            }

            // The ribbon marks today: along the spine of its page, and out at the bottom.
            let ink = theme.ink.cgColor, x = spread.midX + 4, wide = 10.0
            ribbon.backgroundColor = ink
            ribbon.frame = CGRect(x: x, y: spread.minY, width: wide, height: spread.height)
            let tail = CGMutablePath(), top = spread.maxY - 2, bottom = cover.frame.maxY + 17
            tail.addLines(between: [CGPoint(x: x, y: top), CGPoint(x: x + wide, y: top), CGPoint(x: x + wide, y: bottom), CGPoint(x: x + wide / 2, y: bottom - 6), CGPoint(x: x, y: bottom)])
            tail.closeSubpath()
            ribbonTail.path = tail
            ribbonTail.fillColor = ink
        }
        drawEdges()
        toolTip = nil
        removeAllToolTips()
        addToolTip(ribbonArea, owner: "Back to today" as NSString, userData: nil)
    }

    private var ribbonArea: CGRect { CGRect(x: spread.midX - 4, y: spread.maxY + 2, width: 26, height: 34) }

    /// The sheets under each page, thicker on the side that has more of them.
    private func drawEdges() {
        func path(sheets: Int, isLeft: Bool) -> CGPath {
            let path = CGMutablePath()
            let count = sheets == 0 ? 0 : min(5, 1 + sheets / 4)
            for layer in (1...max(1, count)).reversed() where count > 0 {
                let out = CGFloat(layer) * 1.7
                let x = isLeft ? spread.minX - out : spread.midX
                path.addRoundedRect(in: CGRect(x: x, y: spread.minY + out * 0.35, width: spread.width / 2 + out, height: spread.height - out * 0.7), cornerWidth: 4, cornerHeight: 4)
            }
            return path
        }
        leftEdges.path = path(sheets: opening, isLeft: true)
        rightEdges.path = path(sheets: lastOpening - opening, isLeft: false)
    }

    // MARK: By hand

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123, 126, 116: turn(-1) // Left, up, page up
        case 124, 125, 121: turn(1) // Right, down, page down
        case 115: go(to: 0) // Home
        case 119: go(to: lastOpening) // End
        default: super.keyDown(with: event)
        }
    }

    /// The strip along the outer edge of a page, if there's a sheet there to turn.
    private func grip(at point: CGPoint) -> (sheet: Int, isForward: Bool)? {
        guard spread.insetBy(dx: -12, dy: 0).contains(point) else { return nil }
        if point.x > spread.maxX - BookPageView.grip, opening < lastOpening { return (opening, true) }
        if point.x < spread.minX + BookPageView.grip, opening > 0 { return (opening - 1, false) }
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let inside = convert(point, from: superview)
        guard bounds.contains(inside) else { return nil }
        if grip(at: inside) != nil || ribbonArea.contains(inside) { return self }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func resetCursorRects() {
        for x in [spread.minX - 12, spread.maxX - BookPageView.grip] {
            let area = CGRect(x: x, y: spread.minY, width: BookPageView.grip + 12, height: spread.height)
            if grip(at: CGPoint(x: area.midX, y: area.midY)) != nil { addCursorRect(area, cursor: .pointingHand) }
        }
        if opening != lastOpening { addCursorRect(ribbonArea, cursor: .pointingHand) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        if ribbonArea.contains(point) { return go(to: lastOpening) }
        guard let grip = grip(at: point), leaves.isEmpty else { return }
        grab = (grip.sheet, grip.isForward, point, point, 0, false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var held = grab else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !held.moved {
            guard abs(point.x - held.start.x) > 3 else { return }
            guard turnStyle == .paper else { return }
            held.moved = true
            pickUp(held.sheet, isForward: held.isForward)
        }
        held.speed = 0.6 * held.speed + 0.4 * (point.x - held.last.x)
        held.last = point
        grab = held
        // The outer edge follows the pointer round.
        let across = min(max((point.x - spread.midX) / pageSize.width, -1), 1)
        leaves[held.sheet]?.hold(at: acos(across) / .pi)
    }

    override func mouseUp(with event: NSEvent) {
        guard let held = grab else { return }
        grab = nil
        guard held.moved else { return turn(held.isForward ? 1 : -1) }
        let isFlicked = abs(held.speed) > 3
        letGo(held.sheet, left: isFlicked ? held.speed < 0 : (leaves[held.sheet]?.turn ?? 0) > 0.5)
    }

    /// Lifts a sheet without deciding yet where it will end up.
    private func pickUp(_ sheet: Int, isForward: Bool) {
        window?.makeFirstResponder(self)
        rustles()
        _ = leaf(sheet, isForward: isForward)
        if isForward { lay(left: nil, right: 2 * sheet + 3) } else { lay(left: 2 * sheet, right: nil) }
    }

    private func letGo(_ sheet: Int, left: Bool) {
        guard let leaf = leaves[sheet] else { return }
        opening = left ? sheet + 1 : sheet
        send(leaf, sheet, left: left, speed: 1.25)
        moved()
    }

    // MARK: Swiping

    /// Two fingers sideways anywhere over the book turn its pages, also over the text.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        guard window != nil else { return land() }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return event }
            return MainActor.assumeIsolated { self.swiped(event) } ? nil : event
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, !(window.firstResponder is NSText) else { return }
            window.makeFirstResponder(self)
        }
    }

    /// Whether the swipe was used up.
    func swiped(_ event: NSEvent) -> Bool {
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { swipeIsIgnored = false }
        // What's left of a swipe after your fingers have gone. The sheet is on its own by then.
        if !event.momentumPhase.isEmpty { return !swipeIsIgnored }
        let across = event.scrollingDeltaX, down = event.scrollingDeltaY

        if var held = swipe {
            held.distance += across
            held.speed = 0.6 * held.speed + 0.4 * across
            swipe = held
            let sheet = held.sheet
            // About a page's width of swiping takes it all the way over.
            let far = min(max((held.isForward ? -held.distance : held.distance) / (pageSize.width * 0.9), 0), 1)
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                swipe = nil
                let isFlicked = abs(held.speed) > 2.5
                letGo(sheet, left: isFlicked ? held.speed < 0 : (leaves[sheet]?.turn ?? 0) > 0.5)
            } else {
                let turn = acos(1 - 2 * far) / .pi
                leaves[sheet]?.hold(at: held.isForward ? turn : 1 - turn)
            }
            return true
        }
        guard !swipeIsIgnored, event.phase.contains(.changed) || event.phase.contains(.began), abs(across) + abs(down) > 0.5 else { return false }
        guard abs(across) > abs(down) * 1.3 else {
            swipeIsIgnored = abs(down) > 1
            return false
        }
        let isForward = across < 0
        guard isForward ? opening < lastOpening : opening > 0, leaves.count < 4 else {
            swipeIsIgnored = true
            return true
        }
        if turnStyle == .paper {
            let sheet = isForward ? opening : opening - 1
            pickUp(sheet, isForward: isForward)
            swipe = (sheet, isForward, across, across)
        } else {
            turn(isForward ? 1 : -1)
            swipeIsIgnored = true
        }
        return true
    }
}

/// A real page. What's under it shows at its rounded corners.
final class PageHost: NSHostingView<BookPageView> {
    override var isOpaque: Bool { false }
}
