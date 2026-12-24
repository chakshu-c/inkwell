import InkwellCore
import SwiftUI

/// What the timer is showing at one moment. Plain values, so the same drawing code serves
/// the real timer and the previews in Settings.
public struct FaceState: Equatable, Sendable {
    public var phase: Phase = .focus
    public var status: TimerStatus = .ready
    /// How full the well is, from 0 to 1.
    public var inkLevel = 1.0
    public var displaySeconds = 25 * 60
    public var scaleSeconds: TimeInterval = 25 * 60
    /// The number shown is the time so far rather than the time left.
    public var countsUp = false
    /// Counting up without an end, the ink starts again every hour.
    public var isOpenEnded = false
    public var isOvertime = false
    /// The level falls as time passes, rather than rising.
    public var drains = true
    public var title = ""
    /// What you said you're working on.
    public var aim = ""
    public var note = ""
    public var blocksDone = 0
    /// 0 hides the block markers.
    public var blocksPerCycle = 4

    public init() {}

    var isReady: Bool { status == .ready }

    /// Changes when the ink should travel to a new level rather than creep there.
    var journey: String {
        let hour = isOpenEnded ? displaySeconds / 3600 : 0
        return "\(phase.rawValue) \(isReady) \(drains) \(Int(scaleSeconds)) \(hour)"
    }

    /// The big number: minutes, then seconds once the last minute begins.
    var headline: String {
        if isOvertime { return "+\(displaySeconds / 60)" }
        if !countsUp, displaySeconds < 60, !isReady { return "\(displaySeconds)" }
        return "\(displaySeconds / 60)"
    }

    var clock: String { (isOvertime ? "+" : "") + TimeText.clock(displaySeconds) }

    /// How much of the block is behind you.
    var percent: Int {
        if isOvertime { return 100 }
        // The small allowance absorbs floating point noise right on a percent.
        return Int(((drains ? 1 - inkLevel : inkLevel) * 100 + 0.0001).rounded(.down))
    }

    /// "24:12 left", "24:12 so far" or "2:10 over".
    var clockInWords: String {
        if isOvertime { return "\(TimeText.clock(displaySeconds)) over" }
        return countsUp ? "\(clock) so far" : "\(clock) left"
    }

    var spokenTime: String {
        let time = TimeText.spoken(TimeInterval(displaySeconds))
        switch status {
        case .ready: return "\(time), not started"
        case .paused: return "\(time), paused"
        case .running: return isOvertime ? "\(time) over" : countsUp ? "\(time) so far" : "\(time) left"
        }
    }
}

public struct FaceStyle: Equatable {
    public var theme: InkTheme
    public var preferences: Preferences

    public init(theme: InkTheme, preferences: Preferences) {
        self.theme = theme
        self.preferences = preferences
    }
}

/// Everything written on the face, in a single colour.
struct FaceContents: View {
    let state: FaceState
    let style: FaceStyle
    /// Space taken by the notch or menu bar.
    var topInset: CGFloat = 0
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Sizes follow the height of the screen, so a laptop and a big monitor match.
            let unit = Self.unit(for: size)
            let preferences = style.preferences
            let faded = state.status.isPaused ? 0.45 : 1

            ZStack {
                if preferences.showsScale {
                    InkScale(
                        total: state.scaleSeconds, followsLevel: state.drains != state.countsUp,
                        typeface: preferences.typeface, edge: preferences.scaleEdge, unit: unit, color: color
                    )
                    .frame(width: 130 * unit)
                    .frame(maxWidth: .infinity, alignment: preferences.scaleEdge == .left ? .leading : .trailing)
                }

                numerals(unit: unit, size: size).opacity(faded)

                VStack(spacing: 9 * unit) {
                    let showsAim = preferences.showsAimFullScreen && !state.aim.isEmpty && !state.phase.isBreak && !state.status.isPaused
                    if showsAim {
                        Text(state.aim).font(.system(size: 31 * unit, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    }
                    if preferences.showsSubject || state.phase.isBreak || state.status.isPaused {
                        Text(state.title).font(.system(size: (showsAim ? 21 : 31) * unit, weight: showsAim ? .medium : .semibold))
                    }
                    if preferences.showsToday || state.status.isPaused, !state.note.isEmpty {
                        Text(state.note).font(.system(size: 19 * unit, weight: .medium))
                    }
                    if preferences.showsBlocks, state.blocksPerCycle > 1 {
                        BlockMarkers(state: state, unit: unit, color: color).padding(.top, 7 * unit)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: size.width * 0.6)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, topInset + 48 * unit)

                if preferences.showsClock {
                    TimelineView(.everyMinute) { timeline in
                        Text(timeline.date, format: .dateTime.hour().minute())
                            .font(.system(size: 19 * unit, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: preferences.scaleEdge == .left ? .topTrailing : .topLeading)
                    .padding(.horizontal, 44 * unit)
                    .padding(.top, topInset + 54 * unit)
                }
            }
            .foregroundStyle(color)
        }
    }

    /// Everything is sized in thousandths of the screen's height.
    static func unit(for size: CGSize) -> CGFloat { min(size.height, size.width * 0.75) / 1000 }

    private func numerals(unit: CGFloat, size: CGSize) -> some View {
        let preferences = style.preferences
        let inFull = preferences.numerals == .minutesAndSeconds
        let height = (inFull ? 400 : 520) * unit * preferences.numeralSize
        let width = size.width * min(0.94, 0.76 * max(1, preferences.numeralSize))
        return NumeralShape(inFull ? state.clock : state.headline, typeface: preferences.typeface, fixedWidth: inFull)
            .fill(color)
            .frame(width: width, height: height)
            .position(x: size.width / 2, y: size.height * 0.51)
    }
}

/// The ruler down the side. A mark's number is the time shown when the ink reaches it.
private struct InkScale: View {
    let total: TimeInterval
    /// The number shown rises and falls with the ink, rather than against it.
    let followsLevel: Bool
    let typeface: Typeface
    let edge: ScreenEdge
    let unit: CGFloat
    let color: Color

    var body: some View {
        let step = Self.step(for: total)
        Canvas { context, size in
            func y(_ seconds: Double) -> CGFloat { size.height * (1 - seconds / total) }
            func mark(_ seconds: Double, length: CGFloat, weight: CGFloat) {
                let x = edge == .left ? 0 : size.width - length
                context.fill(Path(CGRect(x: x, y: y(seconds) - weight / 2, width: length, height: weight)), with: .color(color))
            }
            // Marks are placed by the time they stand for, so an odd length such as
            // 25 minutes 30 seconds still has its 5 minute marks in the right place.
            for value in stride(from: step.minor, to: total, by: step.minor) {
                // Where the ink stands when the timer says this.
                let height = followsLevel ? value : total - value
                let isMajor = (value / step.major).rounded() * step.major == value
                mark(height, length: (isMajor ? 34 : 15) * unit, weight: (isMajor ? 2.6 : 1.6) * unit)
                if isMajor, y(height) > 28 * unit, y(height) < size.height - 28 * unit {
                    let text = Text(Self.label(value, step: step)).font(typeface.font(size: 19 * unit)).foregroundColor(color)
                    let x = 46 * unit
                    context.draw(text, at: CGPoint(x: edge == .left ? x : size.width - x, y: y(height)), anchor: edge == .left ? .leading : .trailing)
                }
            }
        }
    }

    static func step(for total: TimeInterval) -> (minor: Double, major: Double) {
        let choices: [(minor: Double, major: Double)] = [
            (5, 15), (15, 60), (30, 120), (60, 300), (120, 600), (300, 900), (300, 1800), (900, 3600),
        ]
        return choices.first { total / $0.major <= 6.5 } ?? (1800, 7200)
    }

    private static func label(_ seconds: Double, step: (minor: Double, major: Double)) -> String {
        step.major < 60 ? "\(Int(seconds))" : "\(Int(seconds / 60))"
    }
}

/// One dot per block until the long break: done, under way, or still to come.
private struct BlockMarkers: View {
    let state: FaceState
    let unit: CGFloat
    let color: Color

    var body: some View {
        HStack(spacing: 9 * unit) {
            ForEach(0..<state.blocksPerCycle, id: \.self) { index in
                let isDone = index < state.blocksDone
                let isCurrent = !state.phase.isBreak && index == state.blocksDone
                Circle()
                    .strokeBorder(color.opacity(isDone || isCurrent ? 1 : 0.45), lineWidth: 1.8 * unit)
                    .background(Circle().fill(color).opacity(isDone ? 1 : 0))
                    .overlay { if isCurrent { Circle().fill(color).padding(3.8 * unit) } }
                    .frame(width: 13 * unit, height: 13 * unit)
            }
        }
    }
}
