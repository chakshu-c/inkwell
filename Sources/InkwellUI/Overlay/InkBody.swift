import AppKit
import QuartzCore

/// How much things move, from the settings and the Mac's own Reduce Motion.
struct InkMotion: Equatable {
    /// What to multiply a duration by. 0 means nothing moves.
    var stretch = 1.0
    /// Height of the waves.
    var waves = 1.0

    static let none = InkMotion(stretch: 0, waves: 0)

    @MainActor static func current(_ preferences: Preferences) -> InkMotion {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || preferences.pace == .off { return .none }
        return InkMotion(stretch: preferences.pace.stretch, waves: preferences.waves)
    }
}

/// The ripple after you start, pause or skip. It dies away in about three seconds.
enum Wave {
    static let settlingTime = 3.2

    /// Height above the still surface, as a share of the well's height.
    static func height(at x: Double, after seconds: Double) -> Double {
        guard seconds > 0, seconds < settlingTime else { return 0 }
        let rise = 1 - exp(-10 * seconds)
        let swell = 0.018 * rise * exp(-1.5 * seconds) * (1 - seconds / settlingTime)
        return swell * (sin(2 * .pi * (1.3 * x - 0.75 * seconds)) + 0.45 * sin(2 * .pi * (2.9 * x + 1.15 * seconds)))
    }
}

/// A body of ink: everything below a level, with a slight curl where it meets the sides and a
/// wave along its top while it settles.
///
/// Core Animation moves it, outside this app. The app says once where everything should go
/// and how the wave should look at 24 moments a second, and the Mac draws every frame in
/// between, however busy the app is. Coordinates run downwards.
@MainActor
final class InkBody {
    let layer = CALayer()
    /// Goes up and down with the level. Everything in it is placed from the surface.
    private let surface = CALayer()
    /// The strip where the wave is.
    private let top = CAShapeLayer()
    private let depths = CALayer()

    /// Makes more of the curl and the wave, which would be lost at the size of the mini timer.
    private let exaggeration: Double
    private var size = CGSize.zero
    private var level = 0.0
    private var stirredAt: [CFTimeInterval] = []

    init(exaggeration: Double = 1, color: CGColor? = nil) {
        self.exaggeration = exaggeration
        for layer in [layer, surface, depths] as [CALayer] { layer.anchorPoint = .zero }
        // So that a see-through tint is one even tint, not two where the layers overlap.
        layer.allowsGroupOpacity = true
        surface.addSublayer(depths)
        surface.addSublayer(top)
        layer.addSublayer(surface)
        if let color { paint(color, over: 0) }
    }

    /// Where the surface is, from the top.
    var surfaceY: CGFloat {
        // Nearly dry, the curl sinks out of sight, so that an empty well is truly empty.
        size.height * (1 - level) + curl * (1 - min(1, level * 40))
    }

    private var curl: Double { size.height * 0.008 * exaggeration }
    /// Deep enough to hold the lowest trough of a few waves at once.
    private var strip: Double { size.height * 0.05 * exaggeration + 2 }

    func resize(to size: CGSize) {
        guard size != self.size else { return }
        self.size = size
        Self.still {
            layer.bounds = CGRect(origin: .zero, size: size)
            top.removeAllAnimations()
            stirredAt = []
            top.path = outline(at: 0)
            // One point of overlap, so there's never a gap between the two.
            depths.frame = CGRect(x: 0, y: strip - 1, width: size.width, height: size.height + 2)
            surface.removeAllAnimations()
            surface.position = CGPoint(x: 0, y: surfaceY)
        }
    }

    func paint(_ color: CGColor, over duration: TimeInterval) {
        if duration > 0 {
            top.glide("fillColor", from: top.presentation()?.fillColor ?? top.fillColor, to: color, over: duration)
            depths.glide("backgroundColor", from: depths.presentation()?.backgroundColor ?? depths.backgroundColor, to: color, over: duration)
        }
        Self.still {
            top.fillColor = color
            depths.backgroundColor = color
        }
    }

    /// Goes to a new level: gliding there, or straight away if `duration` is 0.
    func move(to level: Double, over duration: TimeInterval) {
        self.level = min(max(level, 0), 1)
        let y = surfaceY
        // Less than a pixel isn't worth waking the display for.
        if duration == 0, abs(y - surface.position.y) < 0.4, self.level > 0, self.level < 1 { return }
        if duration > 0 {
            surface.glide("position.y", from: surface.presentation()?.position.y ?? surface.position.y, to: y, over: duration)
        }
        Self.still { surface.position.y = y }
    }

    /// Sends a wave across. One that's already under way carries on underneath.
    func stir(_ motion: InkMotion) {
        guard motion.stretch > 0, motion.waves > 0, size.height > 0 else { return }
        let now = CACurrentMediaTime(), lasting = Wave.settlingTime * motion.stretch
        stirredAt = stirredAt.filter { now - $0 < lasting }.suffix(3) + [now]
        let steps = Int(lasting * 24)
        let animation = CAKeyframeAnimation(keyPath: "path")
        animation.values = (0...steps).map { outline(at: now + lasting * Double($0) / Double(steps), motion) }
        animation.duration = lasting
        animation.beginTime = top.convertTime(now, from: nil)
        top.add(animation, forKey: "wave")
    }

    /// The strip along the top at one moment. It always has the same number of points, which
    /// is what lets Core Animation work out the moments in between.
    private func outline(at time: CFTimeInterval, _ motion: InkMotion = .none) -> CGPath {
        let (width, height) = (size.width, size.height)
        let reach = max(height * 0.014 * exaggeration, 0.01)
        let side = min(reach * 6.5, width / 2)
        // The curl is tight, so take small steps near the sides and long ones between.
        let near = [0, 0.05, 0.11, 0.19, 0.31, 0.46, 0.7].map { $0 * side }
        let middle = (0...22).map { side + (width - 2 * side) * Double($0) / 22 }
        let places = near + middle + near.reversed().map { width - $0 }

        let points = places.map { x -> CGPoint in
            var y = -curl * exp(-min(x, width - x) / reach)
            if motion.waves > 0 {
                let wave = stirredAt.reduce(0) { $0 + Wave.height(at: x / width, after: (time - $1) / motion.stretch) }
                y += wave * height * exaggeration * motion.waves
            }
            return CGPoint(x: x, y: min(y, strip - 1))
        }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: strip))
        path.addLine(to: points[0])
        for index in 1..<points.count {
            // A smooth curve through every point.
            let (a, b) = (points[index - 1], points[index])
            let before = points[max(index - 2, 0)], after = points[min(index + 1, points.count - 1)]
            let step = (b.x - a.x) / 3
            func slope(_ p: CGPoint, _ q: CGPoint) -> CGFloat { q.x > p.x ? (q.y - p.y) / (q.x - p.x) : 0 }
            path.addCurve(
                to: b,
                control1: CGPoint(x: a.x + step, y: a.y + step * slope(before, b)),
                control2: CGPoint(x: b.x - step, y: b.y - step * slope(a, after))
            )
        }
        path.addLine(to: CGPoint(x: width, y: strip))
        path.closeSubpath()
        return path
    }

    /// Changes layers without the little animation they'd otherwise add by themselves.
    static func still(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}

extension CALayer {
    /// Animates one property. Set the property itself as well, or it jumps back afterwards.
    func glide(_ key: String, from old: Any?, to new: Any?, over duration: TimeInterval, _ timing: CAMediaTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = old
        animation.toValue = new
        animation.duration = duration
        animation.timingFunction = timing
        add(animation, forKey: key)
    }
}
