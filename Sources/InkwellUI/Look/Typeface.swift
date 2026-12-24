import CoreText
import os
import SwiftUI

/// A face for the numerals: one of the picks below, or any font on your Mac by its family name.
public struct Typeface: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
    public var rawValue: String
    public var id: String { rawValue }

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let clarendon = Typeface(rawValue: "clarendon")
    public static let condensed = Typeface(rawValue: "condensed")
    public static let rounded = Typeface(rawValue: "rounded")
    public static let plain = Typeface(rawValue: "plain")
    public static let didone = Typeface(rawValue: "didone")
    public static let typewriter = Typeface(rawValue: "typewriter")

    /// All of these come with macOS.
    public static let picks = [clarendon, condensed, rounded, plain, didone, typewriter]

    /// Also on every Mac, for a random look.
    static let quirky = ["Chalkduster", "Phosphate", "Rockwell", "Futura", "Cochin", "Copperplate", "Baskerville", "Marker Felt"].map(Typeface.init(rawValue:))

    public var name: String {
        switch self {
        case .clarendon: return "Textbook"
        case .condensed: return "Tall"
        case .rounded: return "Rounded"
        case .plain: return "Plain"
        case .didone: return "Elegant"
        case .typewriter: return "Typewriter"
        default: return rawValue
        }
    }

    public func nsFont(size: CGFloat) -> NSFont {
        func system(_ weight: NSFont.Weight, _ design: NSFontDescriptor.SystemDesign) -> NSFont {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        switch self {
        case .clarendon: return NSFont(name: "Superclarendon-Bold", size: size) ?? system(.black, .serif)
        case .condensed: return NSFont(name: "DINCondensed-Bold", size: size) ?? system(.bold, .default)
        case .rounded: return system(.heavy, .rounded)
        case .plain: return system(.bold, .default)
        case .didone: return NSFont(name: "Didot-Bold", size: size) ?? system(.semibold, .serif)
        case .typewriter: return NSFont(name: "AmericanTypewriter-Bold", size: size) ?? system(.bold, .monospaced)
        default:
            // The heaviest upright face the family has, since these numerals are read from afar.
            return NSFontManager.shared.font(withFamily: rawValue, traits: .boldFontMask, weight: 9, size: size)
                ?? NSFontManager.shared.font(withFamily: rawValue, traits: [], weight: 5, size: size)
                ?? system(.bold, .default)
        }
    }

    public func font(size: CGFloat) -> Font { Font(nsFont(size: size)) }
}

/// Numerals drawn as outlines rather than text, so they can be sized by the height of the
/// digits themselves and filled exactly, whichever face is chosen.
public struct NumeralShape: Shape {
    var text: String
    var typeface: Typeface
    /// Gives every digit the same width, so a running clock doesn't jiggle.
    var fixedWidth: Bool

    public init(_ text: String, typeface: Typeface, fixedWidth: Bool = false) {
        self.text = text
        self.typeface = typeface
        self.fixedWidth = fixedWidth
    }

    public func path(in rect: CGRect) -> Path { Path(outline(in: rect)) }

    /// The same as a Core Graphics path, for drawing without SwiftUI. Y points down.
    func outline(in rect: CGRect, alignment: CGFloat = 0.5) -> CGPath {
        let outline = NumeralOutline.of(text, typeface: typeface, fixedWidth: fixedWidth)
        guard !outline.path.isEmpty, rect.width > 0, rect.height > 0 else { return CGMutablePath() }
        let scale = min(rect.height / outline.digits.height, rect.width / outline.width)
        var transform = CGAffineTransform(
            translationX: rect.minX + (rect.width - scale * outline.width) * alignment,
            y: rect.midY + scale * outline.digits.midY
        ).scaledBy(x: scale, y: -scale)
        return outline.path.copy(using: &transform) ?? outline.path
    }
}

private struct NumeralOutline: @unchecked Sendable {
    private struct Key: Hashable { var text: String; var typeface: Typeface; var fixedWidth: Bool }
    private static let recent = OSAllocatedUnfairLock(initialState: [Key: NumeralOutline]())

    var path: CGPath
    var width: CGFloat
    /// Bounds of a zero, which every numeral is sized by.
    var digits: CGRect

    /// Asking Core Text about every digit takes a while, so this remembers the recent ones.
    static func of(_ text: String, typeface: Typeface, fixedWidth: Bool) -> NumeralOutline {
        let key = Key(text: text, typeface: typeface, fixedWidth: fixedWidth)
        if let known = recent.withLock({ $0[key] }) { return known }
        let made = make(text, typeface: typeface, fixedWidth: fixedWidth)
        recent.withLock {
            if $0.count > 200 { $0.removeAll() }
            $0[key] = made
        }
        return made
    }

    private static func make(_ text: String, typeface: Typeface, fixedWidth: Bool) -> NumeralOutline {
        let font = typeface.nsFont(size: 1000) as CTFont

        func glyph(_ character: Character) -> CGGlyph {
            var units = Array(String(character).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
            return glyphs[0]
        }
        func advance(_ glyph: CGGlyph) -> CGFloat {
            var glyph = glyph
            return CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1))
        }

        let digits = CTFontCreatePathForGlyph(font, glyph("0"), nil)?.boundingBoxOfPath ?? CGRect(x: 0, y: 0, width: 600, height: 700)
        let cell = "0123456789".map { advance(glyph($0)) }.max() ?? 600

        let path = CGMutablePath()
        var x: CGFloat = 0
        for character in text {
            let glyph = glyph(character)
            let advance = advance(glyph)
            let width = fixedWidth && character.isNumber ? cell : advance
            if let outline = CTFontCreatePathForGlyph(font, glyph, nil) {
                // Sit the colon at the middle of the digits rather than on the baseline.
                let lift = ":+".contains(character) ? digits.midY - outline.boundingBoxOfPath.midY : 0
                path.addPath(outline, transform: CGAffineTransform(translationX: x + (width - advance) / 2, y: lift))
            }
            x += width
        }

        if fixedWidth {
            return NumeralOutline(path: path, width: max(x, 1), digits: digits)
        }
        // Centre on the ink of the glyphs instead of their side bearings.
        let bounds = path.boundingBoxOfPath
        var shift = CGAffineTransform(translationX: -bounds.minX, y: 0)
        return NumeralOutline(path: path.copy(using: &shift) ?? path, width: max(bounds.width, 1), digits: digits)
    }
}
