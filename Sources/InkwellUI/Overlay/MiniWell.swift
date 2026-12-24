import AppKit
import InkwellCore
import SwiftUI

/// The mini timer's face: the full-screen well at the size of a fingertip. Nothing in it is
/// redrawn unless it has changed.
final class MiniWell: WellView {
    private let paperMark = CAShapeLayer(), inkMark = CAShapeLayer()
    private let track = CAShapeLayer(), ring = CAShapeLayer()
    private var shown: (state: FaceState, style: FaceStyle, size: CGSize, mark: String)?
    private var wanted: (state: FaceState, style: FaceStyle)?

    init() {
        super.init(exaggeration: 4.5)
        for (mark, side) in [(paperMark, paperSide), (inkMark, inkSide)] {
            mark.anchorPoint = .zero
            side.layer?.addSublayer(mark)
        }
        for band in [track, ring] {
            band.anchorPoint = .zero
            band.fillColor = nil
            inkView.layer?.addSublayer(band)
        }
    }

    override func layout() {
        super.layout()
        if let wanted, shown?.size != bounds.size { draw(wanted.state, wanted.style, motion: .none) }
    }

    func show(_ state: FaceState, _ style: FaceStyle, motion: InkMotion) {
        wanted = (state, style)
        layoutSubtreeIfNeeded()
        draw(state, style, motion: motion)
    }

    private func draw(_ state: FaceState, _ style: FaceStyle, motion: InkMotion) {
        let size = bounds.size
        guard size.height > 0, shown?.state != state || shown?.style != style || shown?.size != size else { return }
        let before = shown
        let (theme, preferences) = (style.theme, style.preferences)
        let mark = MiniMark.text(state, preferences)
        shown = (state, style, size, mark)
        let isBreak = state.phase.isBreak
        let color = isBreak ? theme.wash : theme.ink
        let fillStyle = preferences.miniFill

        let shape = MiniShape(size: size, preferences: preferences)
        layer?.cornerRadius = shape.radius
        layer?.cornerCurve = shape.isRound ? .circular : .continuous
        // The rim keeps an empty well visible on a page of the same colour.
        layer?.borderWidth = fillStyle == .ring ? 0 : shape.rim
        layer?.borderColor = theme.ink.cgColor

        let level = fillStyle == .well ? state.inkLevel : 0
        let duration = fill(to: level, ink: color, paper: theme.paper, journey: state.journey + fillStyle.rawValue, motion: motion)

        InkBody.still {
            track.isHidden = fillStyle != .ring
            ring.isHidden = fillStyle != .ring
            if fillStyle == .ring {
                let path = shape.ring
                for band in [track, ring] {
                    band.path = path
                    band.lineWidth = shape.ringWidth
                    band.lineCap = .butt
                }
                track.strokeColor = theme.onPaper.cgColor.copy(alpha: 0.16)
                // A thin band needs to stand out more than a whole body of ink does.
                ring.strokeColor = (isBreak ? OKLCH(theme.wash).readable(on: theme.paper, atLeast: 3) : theme.bar).cgColor
                if duration > 0 { ring.glide("strokeEnd", from: ring.presentation()?.strokeEnd ?? ring.strokeEnd, to: state.inkLevel, over: duration) }
                ring.strokeEnd = state.inkLevel
            }
            paperMark.fillColor = theme.onPaper.cgColor
            inkMark.fillColor = (isBreak ? theme.onWash : theme.onInk).cgColor
            if before?.size != size || before?.mark != mark || before?.style != style {
                let path = MiniMark.path(mark, state, preferences, in: shape.writingArea)
                paperMark.path = path
                inkMark.path = path
            }
        }
    }
}

/// The mini timer's outline, worked out from its size and the settings.
struct MiniShape {
    let size: CGSize
    let radius: CGFloat
    /// Whole pixels on a Retina display, so it stays crisp.
    let rim: CGFloat
    let ringWidth: CGFloat
    private let isRing: Bool

    init(size: CGSize, preferences: Preferences) {
        self.size = size
        let height = size.height
        radius = min(height * preferences.miniRoundness, min(size.width, height) / 2)
        let thickness = height * 0.024 * preferences.miniRim
        rim = preferences.miniRim == 0 ? 0 : max(1, (thickness * 2).rounded() / 2)
        ringWidth = max(1.5, height * 0.075 * max(preferences.miniRim, 0.25))
        isRing = preferences.miniFill == .ring
    }

    var isRound: Bool { radius >= size.height * 0.49 }

    static func size(_ preferences: Preferences) -> CGSize {
        CGSize(width: (preferences.miniSize * preferences.miniWidth).rounded(), height: preferences.miniSize)
    }

    /// From the top middle, clockwise all the way round.
    var ring: CGPath {
        let inset = ringWidth / 2 + max(1, size.height * 0.03)
        let box = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
        let corner = min(max(0, radius - inset), min(box.width, box.height) / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.midX, y: box.minY))
        let corners = [CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.minY)]
        for (index, point) in corners.enumerated() {
            path.addArc(tangent1End: point, tangent2End: index == 3 ? CGPoint(x: box.midX, y: box.minY) : corners[index + 1], radius: corner)
        }
        path.closeSubpath()
        return path
    }

    /// Room for the numbers, clear of the ring.
    var writingArea: CGRect {
        let box = CGRect(origin: .zero, size: size)
        guard isRing else { return box }
        let inset = ringWidth + size.height * 0.03
        return box.insetBy(dx: inset, dy: inset)
    }
}

/// What stands in the mini timer: the time while it counts, and a play sign when it doesn't.
enum MiniMark {
    /// The words, or nothing when there's a play sign instead.
    static func text(_ state: FaceState, _ preferences: Preferences) -> String {
        guard state.status == .running else { return "" }
        switch preferences.miniShows {
        case .minutes: return state.headline
        case .minutesAndSeconds: return !state.countsUp && !state.isOvertime && state.displaySeconds < 60 ? state.headline : state.clock
        case .percent: return "\(state.percent)%"
        case .inkOnly: return " "
        }
    }

    static func path(_ text: String, _ state: FaceState, _ preferences: Preferences, in rect: CGRect) -> CGPath {
        let (width, height) = (rect.width, rect.height)
        if text.isEmpty { return playSign(centredOn: CGPoint(x: rect.midX, y: rect.midY), height: height * 0.42) }
        if text == " " { return CGMutablePath() }
        /// Everything here is a share of the timer's height.
        func numerals(_ text: String, top: CGFloat, height share: CGFloat, fixedWidth: Bool = false) -> CGPath {
            let side = min(width, height) * 0.13
            let box = CGRect(x: rect.minX + side, y: rect.minY + height * top, width: width - 2 * side, height: height * share)
            return NumeralShape(text, typeface: preferences.typeface, fixedWidth: fixedWidth).outline(in: box)
        }
        if preferences.miniShows == .percent { return numerals(text, top: 0.31, height: 0.38) }
        guard text.contains(":") else { return numerals(text, top: 0.26, height: 0.48) }
        if width > height * 1.7 { return numerals(text, top: 0.27, height: 0.46, fixedWidth: true) }
        // Stacked, because the digits come out much bigger than in one line.
        let parts = text.split(separator: ":")
        let path = CGMutablePath()
        path.addPath(numerals(parts.dropLast().joined(separator: ":"), top: 0.17, height: 0.37))
        path.addPath(numerals(String(parts.last ?? ""), top: 0.625, height: 0.21, fixedWidth: true))
        return path
    }

    static func playSign(centredOn centre: CGPoint, height: CGFloat) -> CGPath {
        let width = height * 0.88
        // A triangle's weight sits towards its flat side, so nudge it right to look centred.
        let left = centre.x - width * 0.42
        let radius = height * 0.09
        let corners = [
            CGPoint(x: left, y: centre.y - height / 2),
            CGPoint(x: left + width, y: centre.y),
            CGPoint(x: left, y: centre.y + height / 2),
        ]
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: centre.y))
        for index in corners.indices {
            path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % 3], radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

/// The mini timer inside a SwiftUI screen, for Settings and the Today page.
struct MiniWellView: NSViewRepresentable {
    let state: FaceState
    let style: FaceStyle
    var motion = InkMotion.none
    /// Changes when the ink should ripple.
    var stirredAt: Date?

    func makeNSView(context: Context) -> MiniWell { MiniWell() }
    func makeCoordinator() -> Memory { Memory() }

    func updateNSView(_ well: MiniWell, context: Context) {
        well.show(state, style, motion: motion)
        if context.coordinator.stirredAt != stirredAt {
            if context.coordinator.stirredAt != nil { well.stir(motion) }
            context.coordinator.stirredAt = stirredAt
        }
    }

    final class Memory { var stirredAt: Date? }
}
