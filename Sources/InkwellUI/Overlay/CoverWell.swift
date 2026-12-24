import AppKit
import InkwellCore
import SwiftUI

/// The full-screen face. Text is drawn twice, once in ink on paper and once in paper on ink,
/// and the ink's own outline decides which one you see.
final class CoverWell: WellView {
    private let topInset: CGFloat
    private var texts: [NSHostingView<FaceContents>] = []
    /// The exact time, riding beside the level like the reading on a gauge.
    private let reading = CAShapeLayer()
    private let readingView = LayerView()
    private var shown: (state: FaceState, style: FaceStyle, size: CGSize)?
    private var wanted: (state: FaceState, style: FaceStyle)?

    init(topInset: CGFloat = 0) {
        self.topInset = topInset
        super.init(exaggeration: 1)
        reading.anchorPoint = .zero
        readingView.layer?.addSublayer(reading)
        addSubview(readingView)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    override func layout() {
        super.layout()
        readingView.frame = bounds
        texts.forEach { $0.frame = bounds }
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
        let changesPhase = shown.map { $0.state.phase.isBreak != state.phase.isBreak } ?? false
        shown = (state, style, size)
        let theme = style.theme, isBreak = state.phase.isBreak
        let duration = fill(to: state.inkLevel, ink: isBreak ? theme.wash : theme.ink, paper: theme.paper, journey: state.journey, motion: motion)

        let colors = [theme.onPaper, isBreak ? theme.onWash : theme.onInk].map(\.color)
        if texts.isEmpty {
            texts = zip([paperSide, inkSide], colors).map { side, color in
                let host = NSHostingView(rootView: FaceContents(state: state, style: style, topInset: topInset, color: color))
                host.safeAreaRegions = []
                host.sizingOptions = []
                host.frame = bounds
                side.addSubview(host)
                return host
            }
        } else {
            for (text, color) in zip(texts, colors) {
                if changesPhase, duration > 0 {
                    let fade = CATransition()
                    fade.duration = 0.35
                    text.layer?.add(fade, forKey: "phase")
                }
                text.rootView = FaceContents(state: state, style: style, topInset: topInset, color: color)
            }
        }
        placeReading(state, style, over: duration)
        setAccessibilityLabel([state.aim, state.title].filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityValue(state.spokenTime)
    }

    private func placeReading(_ state: FaceState, _ style: FaceStyle, over duration: TimeInterval) {
        let preferences = style.preferences, theme = style.theme
        let unit = FaceContents.unit(for: bounds.size)
        let isShown = preferences.showsReading && preferences.numerals == .minutes && !state.isReady
        let height = 26 * unit, isLeft = preferences.scaleEdge == .left
        // Just under the surface, or just above it once there's no room left below.
        let isUnder = surfaceY < bounds.height - 110 * unit
        let y = surfaceY + (isUnder ? 29 : -55) * unit
        InkBody.still {
            reading.isHidden = !isShown
            guard isShown else { return }
            let box = CGRect(x: 0, y: 0, width: 320 * unit, height: height)
            reading.path = NumeralShape(state.clock, typeface: preferences.typeface, fixedWidth: true).outline(in: box, alignment: isLeft ? 0 : 1)
            let color = isUnder ? (state.phase.isBreak ? theme.onWash : theme.onInk) : theme.onPaper
            reading.fillColor = color.cgColor
            reading.opacity = state.status.isPaused ? 0.45 : 1
            if duration > 0 {
                reading.glide("position.y", from: reading.presentation()?.position.y ?? reading.position.y, to: y, over: duration)
            }
            reading.position = CGPoint(x: isLeft ? 108 * unit : bounds.width - 108 * unit - box.width, y: y)
        }
    }
}

/// The overlay while you work underneath it: a light tint that drains down the screen, and a
/// small label with the time.
final class TintWell: WellView {
    private let topInset: CGFloat
    private var label: NSHostingView<TimeTab>?
    private var shown: (state: FaceState, style: FaceStyle, size: CGSize)?

    init(topInset: CGFloat = 0) {
        self.topInset = topInset
        super.init(exaggeration: 1)
        setAccessibilityElement(false)
    }

    func show(_ state: FaceState, _ style: FaceStyle, motion: InkMotion) {
        layoutSubtreeIfNeeded()
        let size = bounds.size
        guard size.height > 0, shown?.state != state || shown?.style != style || shown?.size != size else { return }
        shown = (state, style, size)
        let preferences = style.preferences, theme = style.theme
        let duration = fill(to: state.inkLevel, ink: state.phase.isBreak ? theme.wash : theme.ink, paper: nil, journey: state.journey, motion: motion)
        inkView.layer?.opacity = Float(preferences.tintStrength * (state.status.isPaused ? 0.5 : 1))

        let place = preferences.labelPlace
        guard place != .hidden else {
            label?.removeFromSuperview()
            label = nil
            return
        }
        let isLeft: Bool = switch place {
        case .topLeft, .bottomLeft: true
        case .topRight, .bottomRight: false
        default: preferences.scaleEdge == .left
        }
        let tab = TimeTab(state: state, theme: theme, isLeft: isLeft)
        let label = self.label ?? {
            let host = NSHostingView(rootView: tab)
            host.safeAreaRegions = []
            addSubview(host)
            self.label = host
            return host
        }()
        label.rootView = tab
        let fitting = label.fittingSize
        let y: CGFloat = switch place {
        case .topLeft, .topRight: topInset + 10
        case .bottomLeft, .bottomRight: size.height - fitting.height - 10
        default: min(max(surfaceY - fitting.height / 2, topInset + 4), size.height - fitting.height - 4)
        }
        let before = label.layer?.presentation()?.position.y
        label.frame = CGRect(x: isLeft ? 0 : size.width - fitting.width, y: y, width: fitting.width, height: fitting.height)
        if duration > 0, let before, let layer = label.layer {
            layer.glide("position.y", from: before, to: layer.position.y, over: duration)
        }
    }
}

/// A tab with the time that grows out of the edge of the screen.
private struct TimeTab: View {
    let state: FaceState
    let theme: InkTheme
    let isLeft: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(theme.onInk.color)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(theme.ink.color, in: UnevenRoundedRectangle(
                topLeadingRadius: isLeft ? 0 : 9, bottomLeadingRadius: isLeft ? 0 : 9,
                bottomTrailingRadius: isLeft ? 9 : 0, topTrailingRadius: isLeft ? 9 : 0,
                style: .continuous
            ))
            .fixedSize()
    }

    private var text: String {
        if state.status.isPaused { return "Paused \(state.clock)" }
        return state.phase.isBreak ? "Break \(state.clock)" : state.clock
    }
}

/// The full-screen face inside a SwiftUI screen, for the preview in Settings.
struct CoverWellView: NSViewRepresentable {
    let state: FaceState
    let style: FaceStyle

    func makeNSView(context: Context) -> CoverWell { CoverWell() }
    func updateNSView(_ well: CoverWell, context: Context) { well.show(state, style, motion: .none) }
}
