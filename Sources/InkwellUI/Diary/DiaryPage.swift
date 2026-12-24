import InkwellCore
import SwiftUI

/// What can be on a page of the book.
enum BookPage: Equatable {
    /// The inside of the cover.
    case endpaper
    case title(since: Date, days: Int, seconds: TimeInterval)
    case day(DiaryDay)
}

/// How the pages look, from the settings.
struct DiaryStyle: Equatable {
    var theme: InkTheme
    var cover: RGB
    var pattern: PagePattern
    var hand: String
    var textSize: Double
    var typeface: Typeface
    var shows: Set<Part>
    var goalMinutes: Int
    var today: Date
    var calendar: Calendar
    var dayStartHour: Int
    /// The block being timed, which can't be changed from its page yet.
    var inProgress: UUID?

    enum Part: Hashable { case times, subjects, lengths, outcomes, timeline }

    @MainActor init(settings: SettingsStore, theme: InkTheme, today: Date, calendar: Calendar, inProgress: UUID? = nil) {
        self.theme = theme
        self.today = today
        self.calendar = calendar
        self.inProgress = inProgress
        cover = settings.diaryCover.recipe.rgb
        pattern = settings.diaryPattern
        hand = settings.diaryHand
        textSize = settings.diaryTextSize
        typeface = settings.typeface
        goalMinutes = settings.goalMinutes
        dayStartHour = settings.dayStartHour
        shows = []
        if settings.diaryShowsTimes { shows.insert(.times) }
        if settings.diaryShowsSubjects { shows.insert(.subjects) }
        if settings.diaryShowsLengths { shows.insert(.lengths) }
        if settings.diaryShowsOutcomes { shows.insert(.outcomes) }
        if settings.diaryShowsTimeline { shows.insert(.timeline) }
    }

    /// From one ruled line to the next.
    var rule: CGFloat { (26 * textSize).rounded() }

    /// The handwriting, as large as fits between two lines.
    @MainActor var handFont: NSFont {
        let key = "\(hand) \(rule)"
        if let known = Self.handFonts[key] { return known }
        var size = rule * 0.74
        let manager = NSLayoutManager()
        while size > 6, manager.defaultLineHeight(for: Self.font(hand, size)) > rule { size -= 0.5 }
        let font = Self.font(hand, size)
        Self.handFonts[key] = font
        return font
    }

    /// Every line asks for the font, and trying out sizes takes a while.
    @MainActor private static var handFonts: [String: NSFont] = [:]

    private static func font(_ family: String, _ size: CGFloat) -> NSFont {
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}

/// What you can do from a page.
@MainActor
struct DiaryActions {
    var subjectName: (UUID) -> String = { _ in "" }
    var note: (Date) -> String = { _ in "" }
    var write: (String, Date) -> Void = { _, _ in }
    var report: (Outcome?, DiaryEntry) -> Void = { _, _ in }
    var rename: (String, DiaryEntry) -> Void = { _, _ in }
    var workOn: (DiaryEntry) -> Void = { _ in }
}

/// One page as it lies in the book.
struct BookPageView: View {
    let page: BookPage
    let isLeft: Bool
    let style: DiaryStyle
    let actions: DiaryActions

    static let outerMargin = 34.0, innerMargin = 30.0
    /// Along the outer edge, where a click or a drag turns the page. As wide as it can be
    /// without covering any of the writing.
    static let grip = 33.0

    var body: some View {
        let theme = style.theme
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isLeft ? 5 : 0, bottomLeadingRadius: isLeft ? 5 : 0,
            bottomTrailingRadius: isLeft ? 0 : 5, topTrailingRadius: isLeft ? 0 : 5
        )
        ZStack(alignment: .topLeading) {
            switch page {
            case .endpaper: Endpaper(color: style.cover)
            case .title(let since, let days, let seconds):
                theme.plate.color
                TitlePage(since: since, days: days, seconds: seconds, style: style)
            case .day(let day):
                theme.plate.color
                DayPage(day: day, isLeft: isLeft, style: style, actions: actions)
            }
            // The page dips towards the spine.
            LinearGradient(
                stops: [.init(color: .black.opacity(theme.isDark ? 0.34 : 0.17), location: 0), .init(color: .black.opacity(theme.isDark ? 0.1 : 0.045), location: 0.35), .init(color: .clear, location: 1)],
                startPoint: isLeft ? .trailing : .leading, endPoint: isLeft ? .leading : .trailing
            )
            .frame(width: 46)
            .frame(maxWidth: .infinity, alignment: isLeft ? .trailing : .leading)
            .allowsHitTesting(false)
        }
        .clipShape(shape)
        .foregroundStyle(theme.onPlate.color)
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}

// MARK: - A day

private struct DayPage: View {
    let day: DiaryDay
    let isLeft: Bool
    let style: DiaryStyle
    let actions: DiaryActions

    var body: some View {
        let rule = style.rule, margins = (BookPageView.outerMargin, BookPageView.innerMargin)
        GeometryReader { geometry in
            let top = PageHeader.height + (style.shows.contains(.timeline) ? DayLine.height : 0)
            let lines = max(4, Int((geometry.size.height - top - 26) / rule))
            ZStack(alignment: .topLeading) {
                PagePatternView(pattern: style.pattern, rule: rule, top: top, lines: lines, color: style.theme.onPlate.color)
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(day: day, isLeft: isLeft, style: style).frame(height: PageHeader.height)
                    if style.shows.contains(.timeline) { DayLine(day: day, style: style).frame(height: DayLine.height) }
                    writing(room: CGFloat(lines) * rule)
                }
                .padding(.leading, isLeft ? margins.0 : margins.1)
                .padding(.trailing, isLeft ? margins.1 : margins.0)
            }
        }
    }

    /// The entries take the room they need, and the rest of the page is yours to write on.
    private func writing(room: CGFloat) -> some View {
        let rule = style.rule, note = actions.note(day.day)
        return EntriesThenNotes(rule: rule, notesAtLeast: note.isEmpty ? 1 : 3) {
            if day.entries.isEmpty {
                RuledText(rule: rule) {
                    Text(day.day == style.today ? "Nothing yet. This fills in as you study." : "No study on this day.")
                        .font(.system(size: 13))
                        .foregroundStyle(style.theme.quiet.color)
                }
            } else {
                // The busier the day, the closer together things go. A very busy one scrolls.
                ViewThatFits(in: .vertical) {
                    entries(.roomy)
                    entries(.close)
                    entries(.tight)
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView { entries(.tight) }.scrollIndicators(.never)
                        RuledText(rule: rule) {
                            Text("Scroll to see all \(day.entries.count)").font(.system(size: 12, weight: .medium)).foregroundStyle(style.theme.quiet.color)
                        }
                    }
                }
            }
            NoteEditor(day: day.day, style: style, text: note) { actions.write($0, day.day) }
        }
        .frame(height: room)
    }

    private func entries(_ spacing: EntryLines.Spacing) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(day.entries) { EntryLines(entry: $0, spacing: spacing, style: style, actions: actions) }
        }
    }
}

/// One thing you worked on: the phrase in your hand, and the facts under it in print.
private struct EntryLines: View {
    enum Spacing {
        /// The facts get a line of their own.
        case roomy
        /// The length goes beside the phrase, which can still run on to the next line.
        case close
        /// One line, whatever it says.
        case tight
    }

    let entry: DiaryEntry
    let spacing: Spacing
    let style: DiaryStyle
    let actions: DiaryActions
    @State private var isHovered = false
    @State private var isEditing = false
    @State private var words = ""

    var body: some View {
        let rule = style.rule, quiet = style.theme.quiet.color
        let subject = actions.subjectName(entry.subjectID)
        let isNow = entry.sessionIDs.last == style.inProgress && style.inProgress != nil
        HStack(alignment: .top, spacing: 0) {
            if style.shows.contains(.times) {
                RuledText(rule: rule) {
                    Text(entry.start.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(quiet)
                }
                .frame(width: Locale.current.hourCycle.isTwelveHour ? 62 : 46, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 0) {
                RuledText(rule: rule) {
                    HandwrittenText(entry.aim ?? subject, style: style, lines: spacing == .tight ? 1 : 3)
                        // Finished things are crossed off by the tick, not struck through, so they stay readable.
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if spacing == .roomy, !details(subject, isNow).isEmpty {
                    RuledText(rule: rule) { Text(details(subject, isNow)).font(.system(size: 12)).foregroundStyle(quiet).lineLimit(1) }
                }
            }
            if spacing != .roomy, style.shows.contains(.lengths) {
                RuledText(rule: rule) { Text(TimeText.amount(entry.seconds)).font(.system(size: 12)).monospacedDigit().foregroundStyle(quiet).fixedSize() }
                    .padding(.horizontal, 8)
            }
            if style.shows.contains(.outcomes) {
                if entry.aim != nil, !isNow { mark } else if spacing != .roomy { Color.clear.frame(width: 24, height: rule) }
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(spacing == .tight ? [entry.aim, subject].compactMap { $0 }.joined(separator: "\n") : "")
        .contextMenu { if !isNow { menu } }
        .popover(isPresented: $isEditing, arrowEdge: .bottom) { editor }
        .accessibilityElement(children: .combine)
    }

    private func details(_ subject: String, _ isNow: Bool) -> String {
        var parts: [String] = []
        if style.shows.contains(.subjects), entry.aim != nil { parts.append(subject) }
        if style.shows.contains(.lengths) { parts.append(TimeText.amount(entry.seconds) + (isNow ? " so far" : "")) }
        return parts.joined(separator: ", ")
    }

    private var mark: some View {
        Menu { outcomes } label: {
            Image(systemName: entry.outcome?.symbol ?? "circle.dashed")
                .font(.system(size: entry.outcome == .done ? 15 : 13, weight: .heavy))
                .frame(width: 24, height: style.rule)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(entry.outcome == nil && !isHovered ? 0.25 : 1)
        .help(entry.outcome?.name ?? "How did it go?")
        .accessibilityLabel(entry.outcome?.name ?? "How did it go?")
    }

    @ViewBuilder private var outcomes: some View {
        ForEach(Outcome.allCases, id: \.self) { outcome in
            Button { actions.report(outcome, entry) } label: { Label(outcome.name, systemImage: outcome.symbol) }
        }
        if entry.outcome != nil {
            Divider()
            Button("Clear") { actions.report(nil, entry) }
        }
    }

    @ViewBuilder private var menu: some View {
        if entry.aim != nil { Button("Work on This Again") { actions.workOn(entry) } }
        Button(entry.aim == nil ? "Say What You Worked On…" : "Change the Words…") {
            words = entry.aim ?? ""
            isEditing = true
        }
        if entry.aim != nil {
            Divider()
            outcomes
        }
    }

    private var editor: some View {
        HStack(spacing: 8) {
            TextField("What you worked on", text: $words, prompt: Text("What you worked on"))
                .labelsHidden()
                .frame(width: 280)
                .onSubmit(save)
            Button("Save", action: save).keyboardShortcut(.defaultAction)
        }
        .padding(12)
        .foregroundStyle(.primary)
    }

    private func save() {
        actions.rename(words, entry)
        isEditing = false
    }
}

/// Text in the diary's handwriting. A phrase that runs on takes the next line down.
struct HandwrittenText: View {
    private let text: String
    private let style: DiaryStyle
    private let lines: Int

    init(_ text: String, style: DiaryStyle, lines: Int = 3) {
        self.text = text
        self.style = style
        self.lines = lines
    }

    var body: some View {
        let font = style.handFont
        Text(text)
            .font(Font(font))
            .lineSpacing(max(0, style.rule - NSLayoutManager().defaultLineHeight(for: font)))
            .lineLimit(lines)
    }
}

/// The entries on top at their own height, a blank line, and the notes in all that's left.
private struct EntriesThenNotes: Layout {
    let rule: CGFloat
    let notesAtLeast: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let most = max(rule * 2, bounds.height - rule * (notesAtLeast + 1))
        let entries = min(most, subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: most)).height)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: entries))
        let top = entries + rule
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + top), proposal: ProposedViewSize(width: bounds.width, height: max(rule, bounds.height - top)))
    }
}

/// Sits text on the ruled lines: every line of it takes up exactly one.
struct RuledText: Layout {
    let rule: CGFloat
    /// Where the writing stands, as a share of the way down to the next line.
    static let baseline = 0.76

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let size = text.dimensions(in: ProposedViewSize(width: proposal.width, height: nil))
        let lines = ((size[.lastTextBaseline] - size[.firstTextBaseline]) / rule).rounded() + 1
        return CGSize(width: size.width, height: lines * rule)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        let proposal = ProposedViewSize(width: bounds.width, height: nil)
        let first = text.dimensions(in: proposal)[.firstTextBaseline]
        text.place(at: CGPoint(x: bounds.minX, y: bounds.minY + rule * Self.baseline - first), proposal: proposal)
    }
}

/// The date, printed large in the outer corner as in a desk diary, and what the day came to.
private struct PageHeader: View {
    let day: DiaryDay
    let isLeft: Bool
    let style: DiaryStyle

    static let height = 84.0

    var body: some View {
        let quiet = style.theme.quiet.color
        let date = HStack(alignment: .center, spacing: 12) {
            let number = NumeralShape(day.day.formatted(.dateTime.day()), typeface: style.typeface)
                .fill(style.theme.onPlate.color)
                .frame(width: 56, height: 36)
            let words = VStack(alignment: isLeft ? .leading : .trailing, spacing: 0) {
                Text(day.day == style.today ? "Today" : day.day.formatted(.dateTime.weekday(.wide))).font(.system(size: 17, weight: .bold))
                Text(day.day.formatted(.dateTime.month(.wide).year())).font(.system(size: 12)).foregroundStyle(quiet)
            }
            if isLeft { number; words } else { words; number }
        }
        let total = VStack(alignment: isLeft ? .trailing : .leading, spacing: 0) {
            Text(TimeText.amount(day.seconds)).font(.system(size: 17, weight: .bold)).monospacedDigit()
            Text(goalText).font(.system(size: 12)).foregroundStyle(quiet)
        }
        .opacity(day.seconds > 0 ? 1 : 0)
        HStack(alignment: .center) {
            if isLeft { date } else { total }
            Spacer(minLength: 8)
            if isLeft { total } else { date }
        }
        .padding(.top, 14)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var goalText: String {
        let goal = TimeInterval(style.goalMinutes * 60)
        if goal <= 0 { return "studied" }
        return day.seconds >= goal ? "goal reached" : "of \(TimeText.amount(goal))"
    }
}

/// The day drawn out along a line, with ink where you were studying.
private struct DayLine: View {
    let day: DiaryDay
    let style: DiaryStyle

    static let height = 34.0

    var body: some View {
        let start = style.calendar.startOfDay(for: day.day)
        /// Hours since midnight on the page's own date, so past midnight carries on from 24.
        func hour(_ date: Date) -> Double { date.timeIntervalSince(start) / 3600 }
        let first = min(8, day.stretches.map { hour($0.start) }.min() ?? 8).rounded(.down)
        let last = max(22, day.stretches.map { hour($0.end) }.max() ?? 22).rounded(.up)
        return Canvas { context, size in
            func x(_ hour: Double) -> CGFloat { size.width * (hour - first) / (last - first) }
            let ink = style.theme.onPlate.color, y = 9.0
            context.fill(Path(CGRect(x: 0, y: y - 0.5, width: size.width, height: 1)), with: .color(ink.opacity(0.28)))
            for stretch in day.stretches {
                let from = x(hour(stretch.start)), width = max(2, x(hour(stretch.end)) - from)
                context.fill(Path(roundedRect: CGRect(x: from, y: y - 4, width: width, height: 8), cornerRadius: 2), with: .color(style.theme.bar.color))
            }
            for hour in stride(from: (first / 4).rounded(.up) * 4, to: last, by: 4) {
                let label = Text(Self.name(Int(hour) % 24)).font(.system(size: 9.5)).foregroundColor(style.theme.quiet.color)
                context.fill(Path(CGRect(x: x(hour), y: y - 2.5, width: 1, height: 5)), with: .color(ink.opacity(0.28)))
                context.draw(label, at: CGPoint(x: min(max(x(hour), 10), size.width - 10), y: y + 12))
            }
        }
        .accessibilityHidden(true)
    }

    private static func name(_ hour: Int) -> String {
        guard Locale.current.hourCycle.isTwelveHour else { return "\(hour)" }
        return "\(hour % 12 == 0 ? 12 : hour % 12) \(hour < 12 ? "am" : "pm")"
    }
}

extension Locale.HourCycle {
    var isTwelveHour: Bool { self == .oneToTwelve || self == .zeroToEleven }
}

/// The lines, squares or dots printed on the paper.
private struct PagePatternView: View {
    let pattern: PagePattern
    let rule: CGFloat
    /// Where the first row starts.
    let top: CGFloat
    let lines: Int
    let color: Color

    var body: some View {
        Canvas { context, size in
            let shade = GraphicsContext.Shading.color(color.opacity(0.13))
            let bottom = top + CGFloat(lines) * rule
            switch pattern {
            case .plain: break
            case .ruled:
                for line in 0...lines { context.fill(Path(CGRect(x: 0, y: top + CGFloat(line) * rule - 0.5, width: size.width, height: 1)), with: shade) }
            case .grid:
                for line in 0...lines * 2 { context.fill(Path(CGRect(x: 0, y: top + CGFloat(line) * rule / 2 - 0.25, width: size.width, height: 0.5)), with: .color(color.opacity(0.16))) }
                for x in stride(from: rule / 2, to: size.width, by: rule / 2) {
                    context.fill(Path(CGRect(x: x - 0.25, y: top, width: 0.5, height: bottom - top)), with: .color(color.opacity(0.16)))
                }
            case .dots:
                for line in 0...lines * 2 {
                    for x in stride(from: rule / 2, to: size.width, by: rule / 2) {
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: top + CGFloat(line) * rule / 2 - 0.75, width: 1.5, height: 1.5)), with: .color(color.opacity(0.3)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - The front of the book

private struct TitlePage: View {
    let since: Date
    let days: Int
    let seconds: TimeInterval
    let style: DiaryStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Diary").font(style.typeface.font(size: 46))
            Text("Started on \(since.formatted(.dateTime.day().month(.wide).year()))")
                .font(.system(size: 15))
                .foregroundStyle(style.theme.quiet.color)
            if seconds > 0 {
                Text("\(TimeText.amount(seconds)) on \(days) \(days == 1 ? "day" : "days") so far")
                    .font(.system(size: 15))
                    .foregroundStyle(style.theme.quiet.color)
            }
        }
        .padding(.horizontal, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.bottom, 60)
        .accessibilityElement(children: .combine)
    }
}

/// The coloured paper inside a cover, with waves in it.
private struct Endpaper: View {
    let color: RGB

    var body: some View {
        let base = OKLCH(color)
        let paper = OKLCH(base.lightness + 0.05, base.chroma * 0.9, base.hue).rgb.color
        let wave = OKLCH(base.lightness + 0.16, base.chroma * 0.8, base.hue).rgb.color
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
            for row in stride(from: -20.0, to: size.height + 20, by: 15) {
                var path = Path()
                for x in stride(from: 0.0, through: size.width + 6, by: 6) {
                    let lean = row * 0.021
                    let y = row + 7 * sin(x * 0.021 + lean) + 3 * sin(x * 0.058 - lean * 1.7)
                    x == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                }
                context.stroke(path, with: .color(wave), lineWidth: 1.6)
            }
        }
        .accessibilityHidden(true)
    }
}
