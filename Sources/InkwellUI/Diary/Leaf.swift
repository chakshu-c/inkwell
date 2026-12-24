import AppKit
import QuartzCore

/// A sheet of the book on its way over.
///
/// It's cut into narrow strips from the spine to the outer edge, each at a slightly different
/// angle, which is what makes the paper bend. Core Animation gets every strip's whole path
/// up front and plays it outside this app, so a turn stays smooth whatever else is going on.
@MainActor
final class Leaf {
    /// Holds the strips. Goes into a layer with perspective.
    let layer = CATransformLayer()
    /// The shadows it casts on the page to the left and to the right.
    let shadows = CALayer()

    private static let strips = 30
    private let size: CGSize
    private var fronts: [CALayer] = [], backs: [CALayer] = []
    private let leftShadow = CAGradientLayer(), rightShadow = CAGradientLayer()

    private var resting: Double
    private var journey: (from: Double, to: Double, start: CFTimeInterval, duration: TimeInterval, isFresh: Bool)?
    private var trips = 0

    /// How far over it is: 0 lies on the right, 1 on the left.
    var turn: Double {
        guard let journey else { return resting }
        let share = min(max((CACurrentMediaTime() - journey.start) / journey.duration, 0), 1)
        return journey.from + (journey.to - journey.from) * Self.ease(share, isFresh: journey.isFresh)
    }

    var isMoving: Bool { journey != nil }

    /// `front` is the right-hand page it starts out as, `back` the left-hand page it becomes.
    init(front: CGImage?, back: CGImage?, size: CGSize, paper: CGColor, turn: Double) {
        self.size = size
        resting = turn
        let width = size.width / Double(Self.strips)
        for index in 0..<Self.strips {
            // Neighbours overlap a little, so no light shows through between them.
            func face(_ image: CGImage?, from left: Double, overlaps: Bool) -> CALayer {
                let face = CALayer(), shade = CALayer()
                let full = width + (overlaps ? 0.8 : 0)
                face.anchorPoint = .zero
                face.bounds = CGRect(x: 0, y: 0, width: full, height: size.height)
                face.contents = image
                face.contentsRect = CGRect(x: left / size.width, y: 0, width: full / size.width, height: 1)
                if image == nil { face.backgroundColor = paper }
                face.isDoubleSided = false
                face.edgeAntialiasingMask = [.layerTopEdge, .layerBottomEdge]
                shade.frame = face.bounds
                shade.backgroundColor = .black
                shade.opacity = 0
                shade.edgeAntialiasingMask = []
                face.addSublayer(shade)
                layer.addSublayer(face)
                return face
            }
            fronts.append(face(front, from: Double(index) * width, overlaps: index < Self.strips - 1))
            backs.append(face(back, from: size.width - Double(index + 1) * width, overlaps: index > 0))
        }
        for (shadow, isLeft) in [(leftShadow, true), (rightShadow, false)] {
            shadow.colors = [CGColor(gray: 0, alpha: 0.34), CGColor(gray: 0, alpha: 0.2), CGColor(gray: 0, alpha: 0)]
            shadow.locations = [0, 0.55, 1]
            shadow.startPoint = CGPoint(x: isLeft ? 1 : 0, y: 0.5)
            shadow.endPoint = CGPoint(x: isLeft ? 0 : 1, y: 0.5)
            shadow.anchorPoint = CGPoint(x: isLeft ? 1 : 0, y: 0)
            shadow.position = CGPoint(x: size.width, y: 0)
            shadow.bounds = CGRect(x: 0, y: 0, width: 1, height: size.height)
            shadows.addSublayer(shadow)
        }
        pose(at: turn)
    }

    // MARK: Moving

    /// Holds it still at one point, for turning a page by hand.
    func hold(at turn: Double) {
        trips += 1
        journey = nil
        resting = min(max(turn, 0), 1)
        forEachMovingLayer { $0.removeAllAnimations() }
        pose(at: resting)
    }

    /// Goes to one side by itself. `then` isn't called if something else happens on the way.
    func travel(to target: Double, over duration: TimeInterval, then finish: @escaping @MainActor () -> Void) {
        let from = turn, isFresh = from < 0.02 || from > 0.98
        trips += 1
        let trip = trips
        journey = (from, target, CACurrentMediaTime(), duration, isFresh)
        let steps = max(2, Int(duration * 75))
        let shapes = (0...steps).map { shape(at: from + (target - from) * Self.ease(Double($0) / Double(steps), isFresh: isFresh)) }

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                guard self.trips == trip else { return }
                self.journey = nil
                self.resting = target
                finish()
            }
        }
        func play(_ layer: CALayer, _ key: String, _ values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.duration = duration
            layer.add(animation, forKey: key)
        }
        for index in fronts.indices {
            play(fronts[index], "transform", shapes.map { NSValue(caTransform3D: $0.fronts[index]) })
            play(backs[index], "transform", shapes.map { NSValue(caTransform3D: $0.backs[index]) })
            if let shade = fronts[index].sublayers?.first { play(shade, "opacity", shapes.map { $0.frontShades[index] }) }
            if let shade = backs[index].sublayers?.first { play(shade, "opacity", shapes.map { $0.backShades[index] }) }
        }
        for (shadow, side) in [(leftShadow, \Shape.left), (rightShadow, \Shape.right)] {
            play(shadow, "bounds.size.width", shapes.map { $0[keyPath: side].width })
            play(shadow, "opacity", shapes.map { $0[keyPath: side].opacity })
        }
        pose(at: target)
        CATransaction.commit()
    }

    private func forEachMovingLayer(_ body: (CALayer) -> Void) {
        for face in fronts + backs {
            body(face)
            face.sublayers?.forEach(body)
        }
        [leftShadow, rightShadow].forEach(body)
    }

    /// Turned from the start it gathers speed first. Let go halfway, it's already moving.
    private static func ease(_ share: Double, isFresh: Bool) -> Double {
        isFresh ? share * share * (3 - 2 * share) : 1 - pow(1 - share, 2.4)
    }

    // MARK: Bending

    private struct Shape {
        var fronts: [CATransform3D] = [], backs: [CATransform3D] = []
        var frontShades: [Float] = [], backShades: [Float] = []
        var left = (width: 0.0, opacity: Float(0)), right = (width: 0.0, opacity: Float(0))
    }

    /// Where every strip is at one point in the turn. The outer edge goes ahead on the way up
    /// and trails on the way down, and whatever would dip below the page lies flat on it.
    private func shape(at turn: Double) -> Shape {
        var shape = Shape()
        let width = size.width / Double(Self.strips)
        let bend = 1.55 * sin(2 * .pi * turn) + 0.75 * sin(.pi * turn)
        var x = 0.0, z = 0.0
        for index in 0..<Self.strips {
            let along = (Double(index) + 0.5) / Double(Self.strips) - 0.5
            let angle = min(max(.pi * turn + bend * along, 0), .pi)
            shape.fronts.append(CATransform3DRotate(CATransform3DMakeTranslation(x, 0, z), -angle, 0, 1, 0))
            x += width * cos(angle)
            z += width * sin(angle)
            // Seen from behind, a strip runs from its outer end back to its inner one.
            shape.backs.append(CATransform3DRotate(CATransform3DMakeTranslation(x, 0, z), .pi - angle, 0, 1, 0))
            // Paper gets darker as it turns away from the light above it.
            let away = Float(1 - abs(cos(angle)))
            shape.frontShades.append(0.3 * away)
            shape.backShades.append(0.22 * away)
        }
        // The shadow reaches as far as the page does, and further the higher it hangs.
        let reach = 0.4 * z + 14 * min(1, z / 30), lean = min(max(0.5 + x / size.width, 0), 1), strength = min(1, z / 60)
        shape.right = (min(max(0, x) + reach, size.width), Float(strength * lean))
        shape.left = (min(max(0, -x) + reach, size.width), Float(strength * (1 - lean)))
        return shape
    }

    private func pose(at turn: Double) {
        let shape = shape(at: turn)
        InkBody.still {
            for index in fronts.indices {
                fronts[index].transform = shape.fronts[index]
                backs[index].transform = shape.backs[index]
                fronts[index].sublayers?.first?.opacity = shape.frontShades[index]
                backs[index].sublayers?.first?.opacity = shape.backShades[index]
            }
            leftShadow.bounds.size.width = shape.left.width
            leftShadow.opacity = shape.left.opacity
            rightShadow.bounds.size.width = shape.right.width
            rightShadow.opacity = shape.right.opacity
        }
    }
}
