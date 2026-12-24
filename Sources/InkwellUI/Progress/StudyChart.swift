import InkwellCore
import SwiftUI

/// Study time per day, week or month.
struct StudyChart: View {
    let buckets: [StudyBucket]
    let range: StatsRange
    let calendar: StudyCalendar
    /// Seconds, drawn as a line on daily graphs. 0 hides it.
    let goal: TimeInterval
    /// Picks one subject out in ink and leaves the rest pale.
    let emphasis: UUID?
    let theme: InkTheme
    /// What a subject's part of a bar is drawn in.
    let color: (UUID) -> RGB
    let subjectName: (UUID) -> String

    @State private var hovered: Int?

    private static let height = 262.0, gutter = 50.0, headroom = 18.0, footer = 26.0, margin = 10.0

    var body: some View {
        GeometryReader { geometry in
            let plot = Plot(
                area: CGRect(x: Self.gutter, y: Self.headroom, width: max(1, geometry.size.width - Self.gutter - Self.margin), height: Self.height - Self.headroom - Self.footer),
                count: buckets.count, scale: HourScale(tallest: max(buckets.map(\.seconds).max() ?? 0, showsGoal ? goal : 0))
            )
            let bars = bars
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawAxes(plot, in: context)
                    for (index, parts) in bars.enumerated() { draw(parts, at: index, plot, in: context) }
                    drawLabels(plot, in: context)
                }
                .accessibilityChildren {
                    ForEach(buckets) { bucket in
                        Rectangle()
                            .accessibilityLabel(BucketText.long(bucket, range: range, calendar: calendar))
                            .accessibilityValue(TimeText.spoken(emphasis.map { bucket.secondsBySubject[$0] ?? 0 } ?? bucket.seconds))
                    }
                }
                if let hovered, let bucket = buckets[safe: hovered] {
                    ChartTooltip(bucket: bucket, title: BucketText.long(bucket, range: range, calendar: calendar), theme: theme, subjectName: subjectName)
                        .fixedSize()
                        .modifier(KeptInside(centerX: plot.x(hovered), bottom: plot.y(bucket.seconds) - 8, bounds: geometry.size))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { hover in
                guard case .active(let point) = hover, let index = plot.index(at: point.x) else { return hovered = nil }
                if hovered != index { hovered = index }
            }
        }
        .frame(height: Self.height)
    }

    private var showsGoal: Bool { goal > 0 && range.unit == .day }

    /// Turns bars and hours into places on the page.
    private struct Plot {
        let area: CGRect
        let count: Int
        let scale: HourScale

        var slot: CGFloat { area.width / CGFloat(max(1, count)) }
        var barWidth: CGFloat { min(24, slot * 0.62) }
        func x(_ index: Int) -> CGFloat { area.minX + (CGFloat(index) + 0.5) * slot }
        func y(_ seconds: Double) -> CGFloat { area.maxY - area.height * seconds / scale.top }
        func index(at x: CGFloat) -> Int? { x < area.minX || x >= area.maxX ? nil : Int((x - area.minX) / slot) }
    }

    // MARK: Bars

    private struct Part {
        var color: RGB
        var seconds: TimeInterval
    }

    /// What each bar is made of, from the bottom up. Subjects in the same ink become one part,
    /// and the order is the same in every bar.
    private var bars: [[Part]] {
        let order = buckets.subjectTotals.map(\.subjectID)
        return buckets.map { bucket in
            if let emphasis {
                let picked = bucket.secondsBySubject[emphasis] ?? 0
                return [Part(color: color(emphasis), seconds: picked), Part(color: theme.barMuted, seconds: bucket.seconds - picked)].filter { $0.seconds > 0 }
            }
            return order.reduce(into: []) { parts, subject in
                guard let seconds = bucket.secondsBySubject[subject], seconds > 0 else { return }
                let color = color(subject)
                if let index = parts.firstIndex(where: { $0.color == color }) { parts[index].seconds += seconds } else { parts.append(Part(color: color, seconds: seconds)) }
            }
        }
    }

    private func draw(_ parts: [Part], at index: Int, _ plot: Plot, in context: GraphicsContext) {
        var context = context
        context.opacity = hovered == nil || hovered == index ? 1 : 0.55
        var from = 0.0
        for (position, part) in parts.enumerated() {
            let isTop = position == parts.count - 1
            // Two points of paper between one part and the next.
            let bottom = plot.y(from) - (position == 0 ? 0 : 2), top = min(plot.y(from + part.seconds), bottom - 1)
            let shape = Path(roundedRect: CGRect(x: plot.x(index) - plot.barWidth / 2, y: top, width: plot.barWidth, height: bottom - top),
                             cornerRadii: RectangleCornerRadii(topLeading: isTop ? 4 : 0, topTrailing: isTop ? 4 : 0))
            context.fill(shape, with: .color(part.color.color))
            from += part.seconds
        }
    }

    // MARK: Axes and labels

    private func drawAxes(_ plot: Plot, in context: GraphicsContext) {
        func label(_ text: String, at point: CGPoint, _ anchor: UnitPoint) {
            context.draw(Text(text).font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.quiet.color), at: point, anchor: anchor)
        }
        for mark in plot.scale.marks {
            context.fill(Path(CGRect(x: plot.area.minX, y: plot.y(mark) - 0.5, width: plot.area.width, height: 1)), with: .color(theme.hairline.color))
            label(mark == 0 ? "0" : TimeText.amount(mark), at: CGPoint(x: plot.area.minX - 9, y: plot.y(mark)), .trailing)
        }
        for position in axisPositions {
            let text = BucketText.short(buckets[position], range: range, calendar: calendar, isLast: position == buckets.count - 1)
            draw(text, in: theme.quiet, weight: .regular, centredOn: plot.x(position), top: plot.area.maxY + 8, plot, context)
        }
    }

    private func drawLabels(_ plot: Plot, in context: GraphicsContext) {
        if showsGoal {
            var line = Path()
            line.move(to: CGPoint(x: plot.area.minX, y: plot.y(goal)))
            line.addLine(to: CGPoint(x: plot.area.maxX, y: plot.y(goal)))
            context.stroke(line, with: .color(theme.quiet.color), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            let text = context.resolve(Text("Goal \(TimeText.amount(goal))").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.quiet.color))
            let size = text.measure(in: plot.area.size)
            let box = CGRect(x: plot.area.maxX - size.width - 4, y: plot.y(goal) - size.height - 3, width: size.width, height: size.height)
            context.fill(Path(box.insetBy(dx: -4, dy: 0)), with: .color(theme.paper.color.opacity(0.85)))
            context.draw(text, in: box)
        }
        guard hovered == nil else { return }
        for index in labelledBars {
            draw(TimeText.amount(buckets[index].seconds), in: theme.onPaper, weight: .semibold, centredOn: plot.x(index), bottom: plot.y(buckets[index].seconds) - 3, plot, context)
        }
    }

    /// Centred on its bar, unless that would run off the edge.
    private func draw(
        _ words: String, in color: RGB, weight: Font.Weight, centredOn x: CGFloat, top: CGFloat? = nil, bottom: CGFloat? = nil, _ plot: Plot, _ context: GraphicsContext
    ) {
        let text = context.resolve(Text(words).font(.system(size: 12, weight: weight)).monospacedDigit().foregroundStyle(color.color))
        let size = text.measure(in: plot.area.size)
        let left = min(x - size.width / 2, plot.area.maxX + Self.margin - size.width)
        context.draw(text, in: CGRect(origin: CGPoint(x: left, y: top ?? (bottom ?? 0) - size.height), size: size))
    }

    /// Names the best bar and the newest, and leaves the rest to the axis and the tooltip.
    private var labelledBars: Set<Int> {
        guard emphasis == nil, let best = buckets.indices.max(by: { buckets[$0].seconds < buckets[$1].seconds }), buckets[best].seconds > 0 else { return [] }
        let last = buckets.count - 1
        // Side by side on a crowded graph the two labels would run into each other.
        if buckets[last].seconds <= 0 || (range == .month && abs(best - last) < 3) { return [best] }
        return [best, last]
    }

    private var axisPositions: [Int] {
        let last = buckets.count - 1
        let step = range == .month ? 7 : range == .quarter ? 2 : 1
        return stride(from: last, through: 0, by: -step).reversed()
    }
}

/// Places the tooltip above its bar without letting it leave the graph.
private struct KeptInside: ViewModifier {
    let centerX: CGFloat
    let bottom: CGFloat
    let bounds: CGSize
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { geometry in
                Color.clear
                    .onAppear { size = geometry.size }
                    .onChange(of: geometry.size) { size = $1 }
            })
            .offset(
                x: min(max(centerX - size.width / 2, 0), max(0, bounds.width - size.width)),
                y: max(0, bottom - size.height)
            )
            .opacity(size == .zero ? 0 : 1)
            .allowsHitTesting(false)
    }
}

private struct ChartTooltip: View {
    let bucket: StudyBucket
    let title: String
    let theme: InkTheme
    let subjectName: (UUID) -> String

    var body: some View {
        let rows = [bucket].subjectTotals
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12)).opacity(0.8)
            Text(bucket.seconds > 0 ? TimeText.amount(bucket.seconds) : "Nothing logged").font(.system(size: 17, weight: .semibold))
            if rows.count > 1 {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
                    ForEach(rows.prefix(5), id: \.subjectID) { row in
                        GridRow {
                            Text(TimeText.amount(row.seconds)).fontWeight(.semibold).monospacedDigit().gridColumnAlignment(.trailing)
                            Text(subjectName(row.subjectID)).lineLimit(1)
                        }
                    }
                    if rows.count > 5 {
                        GridRow {
                            Text(TimeText.amount(rows.dropFirst(5).reduce(0) { $0 + $1.seconds })).fontWeight(.semibold)
                            Text("in \(rows.count - 5) more")
                        }
                    }
                }
                .font(.system(size: 12))
                .padding(.top, 2)
            }
        }
        .foregroundStyle(theme.plate.color)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.onPlate.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Tidy steps for an axis of hours and minutes.
struct HourScale {
    let marks: [Double]
    var top: Double { marks.last ?? 3600 }

    init(tallest seconds: TimeInterval) {
        let steps: [Double] = [5, 10, 15, 30, 60, 120, 180, 240, 360, 480, 600, 1200, 1800, 3000, 6000].map { $0 * 60 }
        // Leave a little headroom so the label above the tallest bar fits.
        let needed = max(seconds * 1.08, 30 * 60)
        let step = steps.first { needed / $0 <= 5 } ?? 12000 * 60
        marks = Array(stride(from: 0, through: (needed / step).rounded(.up) * step, by: step))
    }
}

/// Names for the bars.
enum BucketText {
    static func short(_ bucket: StudyBucket, range: StatsRange, calendar: StudyCalendar, isLast: Bool) -> String {
        switch range {
        case .week: return isLast ? "Today" : bucket.start.formatted(.dateTime.weekday(.abbreviated).locale(.forDates))
        case .month: return isLast ? "Today" : bucket.start.formatted(.dateTime.day().month(.abbreviated).locale(.forDates))
        case .quarter: return isLast ? "This week" : bucket.start.formatted(.dateTime.day().month(.abbreviated).locale(.forDates))
        case .year: return bucket.start.formatted(.dateTime.month(.abbreviated).locale(.forDates))
        }
    }

    static func long(_ bucket: StudyBucket, range: StatsRange, calendar: StudyCalendar) -> String {
        switch range {
        case .week, .month: return bucket.start.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.forDates))
        case .quarter:
            let last = calendar.adding(-1, to: bucket.end)
            return "\(bucket.start.formatted(.dateTime.day().month(.abbreviated).locale(.forDates))) to \(last.formatted(.dateTime.day().month(.abbreviated).locale(.forDates)))"
        case .year: return bucket.start.formatted(.dateTime.month(.wide).year().locale(.forDates))
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension Locale {
    /// Puts dates in your region's order even if the Mac's language comes from elsewhere, so
    /// US English in the UK reads "24 December" rather than "December 24".
    static var forDates: Locale {
        var parts = Locale.Components(locale: .current)
        parts.languageComponents.region = Locale.current.region ?? parts.languageComponents.region
        return Locale(components: parts)
    }
}
