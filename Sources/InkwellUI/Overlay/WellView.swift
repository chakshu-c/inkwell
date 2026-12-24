import AppKit
import SwiftUI

/// Paper, ink up to a level, and something written across both that changes colour where the
/// ink begins. The mini timer and the full screen are both one of these.
@MainActor
class WellView: NSView {
    /// What's written on the paper, and the same again for where the ink covers it.
    let paperSide = LayerView(), inkSide = LayerView()
    let inkView = LayerView()
    private let ink: InkBody
    /// The same shape as the ink. It cuts out what's written on top of it.
    private let stencil: InkBody
    private var journey: String?

    static let journeyTime = 1.1

    init(exaggeration: Double) {
        ink = InkBody(exaggeration: exaggeration)
        stencil = InkBody(exaggeration: exaggeration, color: .black)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        [paperSide, inkView, inkSide].forEach(addSubview)
        inkView.layer?.addSublayer(ink.layer)
        inkSide.layer?.mask = stencil.layer
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        for view in [paperSide, inkView, inkSide] { view.frame = bounds }
        ink.resize(to: bounds.size)
        stencil.resize(to: bounds.size)
    }

    /// Where the ink's surface is, from the top.
    var surfaceY: CGFloat { ink.surfaceY }

    /// Shows the ink at this level. When `journey` is new it glides there; otherwise it only
    /// has a hair's breadth to go. Returns how long the glide takes.
    @discardableResult
    func fill(to level: Double, ink color: RGB, paper: RGB?, journey: String, motion: InkMotion) -> TimeInterval {
        let isFirst = self.journey == nil
        let duration = isFirst || journey == self.journey ? 0 : Self.journeyTime * motion.stretch
        self.journey = journey
        if let paper, let layer {
            if duration > 0 { layer.glide("backgroundColor", from: layer.presentation()?.backgroundColor, to: paper.cgColor, over: duration) }
            layer.backgroundColor = paper.cgColor
        }
        ink.paint(color.cgColor, over: duration)
        ink.move(to: level, over: duration)
        stencil.move(to: level, over: duration)
        return duration
    }

    func stir(_ motion: InkMotion) {
        layoutSubtreeIfNeeded()
        ink.stir(motion)
        stencil.stir(motion)
    }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// Called when the Mac switches between light and dark.
    var appearanceChanged: () -> Void = {}

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceChanged()
    }
}

/// A view that only holds layers. Clicks go to whatever is behind it.
final class LayerView: NSView {
    /// Holds views as well, which do want clicks.
    var passesClicks = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard passesClicks, let view = super.hitTest(point), view !== self else { return nil }
        return view
    }
}
