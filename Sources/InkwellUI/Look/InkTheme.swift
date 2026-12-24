import SwiftUI

/// The colour the timer is filled with: one of the bottles below, or any colour as a hex
/// number such as #9E296B.
public struct Ink: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
    public var rawValue: String
    public var id: String { rawValue }

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ color: RGB) { rawValue = color.hex }

    /// Named after the classic fountain pen colours. Lightness, chroma and hue: change these,
    /// or add a line, to change what's on offer.
    ///
    /// The last two are its lightness on the graph, on light and on dark paper. Inks to write
    /// with are all about equally dark, so stacked in one bar they'd look alike. These keep
    /// every two of them apart, for colour-blind eyes as well.
    private static let shelf: [(ink: String, name: String, recipe: OKLCH, onLight: Double, onDark: Double)] = [
        ("royalBlue", "Royal blue", OKLCH(0.37, 0.165, 270), 0.37, 0.70),
        ("turquoise", "Turquoise", OKLCH(0.41, 0.085, 212), 0.60, 0.86),
        ("green", "Green", OKLCH(0.38, 0.090, 158), 0.46, 0.66),
        ("olive", "Olive", OKLCH(0.40, 0.080, 118), 0.56, 0.78),
        ("sepia", "Sepia", OKLCH(0.38, 0.070, 58), 0.62, 0.88),
        ("rust", "Rust", OKLCH(0.42, 0.125, 42), 0.48, 0.68),
        ("oxblood", "Oxblood", OKLCH(0.37, 0.135, 20), 0.38, 0.56),
        ("raspberry", "Raspberry", OKLCH(0.42, 0.165, 358), 0.54, 0.76),
        ("violet", "Violet", OKLCH(0.38, 0.165, 302), 0.52, 0.54),
        ("blueBlack", "Blue-black", OKLCH(0.33, 0.050, 252), 0.30, 0.56),
        ("black", "Black", OKLCH(0.26, 0.004, 270), 0.17, 0.97),
    ]

    public static let bottles = shelf.map { Ink(rawValue: $0.ink) }
    public static let royalBlue = Ink(rawValue: "royalBlue")
    public static let oxblood = Ink(rawValue: "oxblood")
    public static let blueBlack = Ink(rawValue: "blueBlack")

    public var isYourOwn: Bool { !Self.shelf.contains { $0.ink == rawValue } }
    public var name: String { Self.shelf.first { $0.ink == rawValue }?.name ?? "Your own" }

    var recipe: OKLCH {
        if let bottle = Self.shelf.first(where: { $0.ink == rawValue }) { return bottle.recipe }
        var recipe = OKLCH(RGB(hex: rawValue) ?? RGB(red: 0.2, green: 0.2, blue: 0.2))
        // Keep any colour dark enough for paper-coloured text to be readable on it.
        recipe.lightness = min(max(recipe.lightness, 0.22), 0.46)
        return recipe
    }

    /// The colour as you picked it, before it's adjusted.
    var picked: RGB { RGB(hex: rawValue) ?? recipe.rgb }

    /// The colour of a subject on the graph.
    func onGraph(isDark: Bool) -> OKLCH {
        guard let bottle = Self.shelf.first(where: { $0.ink == rawValue }) else { return OKLCH(picked) }
        let isMuted = bottle.recipe.chroma < 0.08
        return OKLCH(isDark ? bottle.onDark : bottle.onLight, isMuted ? bottle.recipe.chroma : 0.165, bottle.recipe.hue)
    }
}

/// What the ink goes on: light, dark, whichever the Mac is, or any colour as a hex number.
public struct Paper: RawRepresentable, Codable, Hashable, Sendable {
    public var rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ color: RGB) { rawValue = color.hex }

    public static let matchSystem = Paper(rawValue: "matchSystem")
    public static let light = Paper(rawValue: "light")
    public static let dark = Paper(rawValue: "dark")

    /// The ones offered in Settings.
    static let shelf: [(paper: Paper, name: String)] = [
        (.matchSystem, "Like the Mac"), (.light, "Light"), (.dark, "Dark"),
        (Paper(rawValue: "#F6E7D8"), "Peach"), (Paper(rawValue: "#F2E3A9"), "Manila"), (Paper(rawValue: "#D5E8D8"), "Mint"), (Paper(rawValue: "#D9E3F2"), "Airmail"),
        (Paper(rawValue: "#E9D8EA"), "Lilac"), (Paper(rawValue: "#8C9AA6"), "Slate"), (Paper(rawValue: "#1E2A26"), "Blackboard"), (Paper(rawValue: "#000000"), "Black"),
    ]

    var name: String { Self.shelf.first { $0.paper == self }?.name ?? "Your own" }
    var isYourOwn: Bool { !Self.shelf.contains { $0.paper == self } }

    var color: RGB? { RGB(hex: rawValue) }

    func isDark(systemIsDark: Bool) -> Bool {
        switch self {
        case .light: return false
        case .dark: return true
        default: return color.map { OKLCH($0).lightness < 0.6 } ?? systemIsDark
        }
    }
}

/// Every colour the app draws with, worked out from an ink and the paper.
public struct InkTheme: Equatable, Sendable {
    public var isDark: Bool

    /// What shows once the ink has drained away.
    public var paper: RGB
    /// The ink left to get through.
    public var ink: RGB
    /// The ink of a break: the same one diluted, or another one of your choice.
    public var wash: RGB

    public var onPaper: RGB
    public var onInk: RGB
    public var onWash: RGB

    // Graph, diary and controls.
    public var bar: RGB
    public var barMuted: RGB
    public var quiet: RGB
    public var hairline: RGB
    public var plate: RGB
    public var onPlate: RGB
    /// What a page lies on.
    public var desk: RGB

    public init(ink bottle: Ink, breakInk: Ink? = nil, paper sheet: Paper = .light, systemIsDark: Bool = false) {
        let recipe = bottle.recipe
        let (l, c, h) = (recipe.lightness, recipe.chroma, recipe.hue)
        func tone(_ lightness: Double, _ chroma: Double) -> RGB { OKLCH(lightness, min(c, chroma), h).rgb }

        isDark = sheet.isDark(systemIsDark: systemIsDark)
        if isDark {
            paper = tone(0.20, 0.075)
            ink = OKLCH(max(l, 0.37) + 0.03, c * 0.95, h).rgb
            wash = OKLCH(0.32, c * 0.5, h).rgb
            onPaper = tone(0.81, 0.10)
            onInk = tone(0.955, 0.02)
            onWash = tone(0.90, 0.06)
            bar = tone(0.70, 0.14)
            barMuted = tone(0.40, 0.045)
            quiet = tone(0.72, 0.045)
            hairline = tone(0.32, 0.05)
            plate = tone(0.27, 0.06)
            onPlate = tone(0.94, 0.025)
            desk = tone(0.155, 0.055)
        } else {
            paper = tone(0.945, 0.012)
            ink = recipe.rgb
            wash = tone(0.83, 0.065)
            onPaper = recipe.rgb
            onInk = tone(0.945, 0.012)
            onWash = recipe.rgb
            bar = recipe.rgb
            barMuted = tone(0.80, 0.035)
            quiet = tone(0.47, 0.045)
            hairline = tone(0.87, 0.018)
            plate = tone(0.975, 0.006)
            onPlate = recipe.rgb
            desk = tone(0.885, 0.022)
        }
        // The palest inks need a little help on their own dilution.
        onWash = OKLCH(onWash).readable(on: wash, atLeast: 4.5)

        if let color = sheet.color {
            // Your own paper: keep its colour and move whatever is written on it until it reads.
            let base = OKLCH(color)
            paper = color
            onPaper = OKLCH(onPaper).readable(on: paper, atLeast: 5)
            bar = OKLCH(bar).readable(on: paper, atLeast: 3)
            quiet = OKLCH(quiet).readable(on: paper, atLeast: 4.5)
            ink = OKLCH(ink).readable(on: paper, atLeast: 1.7)
            onInk = OKLCH(onInk).readable(on: ink, atLeast: 5)
            wash = OKLCH(wash).readable(on: paper, atLeast: 1.25)
            onWash = OKLCH(onWash).readable(on: wash, atLeast: 4.5)
            hairline = OKLCH(base.lightness + (isDark ? 0.10 : -0.08), base.chroma, base.hue).rgb
            barMuted = OKLCH(base.lightness + (isDark ? 0.18 : -0.15), base.chroma, base.hue).rgb
            desk = OKLCH(max(0, base.lightness - (isDark ? 0.045 : 0.06)), base.chroma * 1.1, base.hue).rgb
            plate = OKLCH(isDark ? base.lightness + 0.07 : min(0.985, base.lightness + 0.03), base.chroma * 0.8, base.hue).rgb
            onPlate = OKLCH(onPlate).readable(on: plate, atLeast: 5)
        }

        if let breakInk {
            let other = breakInk.recipe
            wash = isDark ? OKLCH(max(other.lightness, 0.37) + 0.03, other.chroma * 0.95, other.hue).rgb : other.rgb
            onWash = OKLCH(0.95, min(other.chroma, 0.02), other.hue).readable(on: wash, atLeast: 5)
        }
    }
}

extension InkTheme {
    /// This ink on the graph, for when subjects have inks of their own.
    func part(in ink: Ink) -> RGB { ink.onGraph(isDark: isDark).readable(on: paper, atLeast: 3) }
}

extension OKLCH {
    /// The nearest shade of this colour that stands out from `background` by `contrast`.
    func readable(on background: RGB, atLeast contrast: Double) -> RGB {
        if rgb.contrast(with: background) >= contrast { return rgb }
        // Try both ways and keep whichever has to move least.
        func search(_ step: Double) -> (moved: Double, rgb: RGB)? {
            var shade = self
            while (0...1).contains(shade.lightness + step) {
                shade.lightness += step
                if shade.rgb.contrast(with: background) >= contrast { return (abs(shade.lightness - lightness), shade.rgb) }
            }
            return nil
        }
        let found = [search(0.01), search(-0.01)].compactMap { $0 }
        return found.min { $0.moved < $1.moved }?.rgb ?? (OKLCH(background).lightness < 0.6 ? RGB(red: 1, green: 1, blue: 1) : RGB(red: 0, green: 0, blue: 0))
    }
}
