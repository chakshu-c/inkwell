// Draws the app icon and writes AppIcon.icns beside this file.
//   swift Support/make-icon.swift
import AppKit
import CoreText

let ink = NSColor(srgbRed: 0.134, green: 0.180, blue: 0.569, alpha: 1)
let paper = NSColor(srgbRed: 0.914, green: 0.925, blue: 0.957, alpha: 1)

/// The outline of some text, centred on `center`, with digits `height` tall.
func outline(_ text: String, height: CGFloat, center: CGPoint) -> CGPath {
    let font = CTFontCreateWithName("Superclarendon-Bold" as CFString, 1000, nil)
    let path = CGMutablePath()
    var x: CGFloat = 0
    for unit in text.utf16 {
        var unit = unit, glyph = CGGlyph(0), advance = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { path.addPath(shape, transform: .init(translationX: x, y: 0)) }
        x += advance.width - 28 // Set a little tighter than text.
    }
    let box = path.boundingBoxOfPath
    let scale = height / box.height
    var move = CGAffineTransform(translationX: center.x - scale * box.midX, y: center.y - scale * box.midY).scaledBy(x: scale, y: scale)
    return path.copy(using: &move)!
}

func draw(in context: CGContext, size: CGFloat) {
    context.scaleBy(x: size / 1024, y: size / 1024)
    // Apple's icon grid: an 824 point rounded square with room around it.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.addPath(CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil))
    context.clip()
    context.setFillColor(paper.cgColor)
    context.fill(tile)

    // The ink, a little over half full, curling up where it meets the sides.
    let level: CGFloat = 520
    let well = CGMutablePath()
    well.move(to: CGPoint(x: tile.minX, y: tile.minY))
    for x in stride(from: tile.minX, through: tile.maxX, by: 2) {
        well.addLine(to: CGPoint(x: x, y: level + 26 * exp(-min(x - tile.minX, tile.maxX - x) / 30)))
    }
    well.addLine(to: CGPoint(x: tile.maxX, y: tile.minY))
    well.closeSubpath()
    context.setFillColor(ink.cgColor)
    context.addPath(well)
    context.fillPath()

    let numerals = outline("25", height: 400, center: CGPoint(x: 512, y: 512))
    context.addPath(numerals)
    context.fillPath()
    context.addPath(well)
    context.clip()
    context.setFillColor(paper.cgColor)
    context.addPath(numerals)
    context.fillPath()
}

func png(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    draw(in: NSGraphicsContext(bitmapImageRep: rep)!.cgContext, size: CGFloat(pixels))
    return rep.representation(using: .png, properties: [:])!
}

let support = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try png(points).write(to: set.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(points * 2).write(to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", support.appendingPathComponent("AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
print(tool.terminationStatus == 0 ? "Wrote AppIcon.icns" : "iconutil failed")
