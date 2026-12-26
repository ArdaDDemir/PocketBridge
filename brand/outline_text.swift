// Turns a text into outlines, so that a logo can contain it without needing the font.
//
//     swift outline_text.swift <font file> <text> <weight> <size> <tracking>
//
// `tracking` is extra space between the letters in em; negative values move them closer together.
// The font is read from the file. Nothing is installed on this computer.
//
// Prints one line of JSON for gen_assets.py: "d" is the path data, "advance" the width of the text and "capHeight"
// the height of its capitals. As usual in SVG, y grows downwards. The text starts at x = 0, its baseline is y = 0.
//
// Exit codes: 2 wrong arguments, 3 the font cannot be read, 4 the text has no outlines.

import CoreText
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 6, let weight = Double(arguments[3]), let size = Double(arguments[4]), size > 0,
      let tracking = Double(arguments[5]) else {
    fail("usage: outline_text.swift <font file> <text> <weight> <size> <tracking>", exitCode: 2)
}
guard let font = loadFont(path: arguments[1], weight: weight, size: size) else {
    fail("cannot read the font: \(arguments[1])", exitCode: 3)
}
let line = CTLineCreateWithAttributedString(NSAttributedString(string: arguments[2], attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(tracking * size),
]))
let pathData = outlines(of: line)
guard !pathData.isEmpty else {
    fail("the text has no outlines", exitCode: 4)
}
let result: [String: Any] = [
    "advance": roundToHundredths(CTLineGetTypographicBounds(line, nil, nil, nil)),
    "capHeight": roundToHundredths(CTFontGetCapHeight(font)),
    "d": pathData,
]
let json = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
print(String(data: json, encoding: .utf8)!)

/// The font in the wanted weight, or in its default weight if it is not a variable font.
func loadFont(path: String, weight: Double, size: Double) -> CTFont? {
    guard let provider = CGDataProvider(filename: path), let file = CGFont(provider) else { return nil }
    let font = CTFontCreateWithGraphicsFont(file, size, nil, nil)

    // CoreText translates the names of the axes ("Weight", "Ağırlık"), so look for the identifier.
    let weightAxis = NSNumber(value: 0x7767_6874) // "wght"
    let axes = CTFontCopyVariationAxes(font) as? [[String: Any]] ?? []
    let hasWeightAxis = axes.contains { $0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber == weightAxis }
    guard hasWeightAxis else { return font }

    // CoreText only creates variations of fonts it knows. This registration ends with the process.
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: path) as CFURL, .process, nil)
    let attributes: [CFString: Any] = [
        kCTFontNameAttribute: CTFontCopyPostScriptName(font),
        kCTFontVariationAttribute: [weightAxis: NSNumber(value: weight)],
    ]
    let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
    let weighted = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    // If something goes wrong, CoreText answers with another font instead of an error. Never draw with that one.
    return CTFontCopyFamilyName(weighted) == CTFontCopyFamilyName(font) ? weighted : font
}

/// The path data of all letters of a line, each one at its place.
func outlines(of line: CTLine) -> String {
    var pathData = ""
    for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
        CTRunGetPositions(run, CFRangeMake(0, count), &positions)
        // Not always the font from the file: letters that it lacks come from a system font.
        let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
        for (glyph, position) in zip(glyphs, positions) {
            // Moves the letter to its place and flips it, because y grows upwards in CoreText.
            var placement = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: position.y)
            // Spaces have no outline.
            guard let outline = CTFontCreatePathForGlyph(font, glyph, &placement) else { continue }
            pathData += svgPathData(outline)
        }
    }
    return pathData
}

/// A path in the notation of the SVG attribute `d`.
func svgPathData(_ path: CGPath) -> String {
    var pathData = ""
    path.applyWithBlock { element in
        let command: String
        let pointCount: Int
        switch element.pointee.type {
        case .moveToPoint: (command, pointCount) = ("M", 1)
        case .addLineToPoint: (command, pointCount) = ("L", 1)
        case .addQuadCurveToPoint: (command, pointCount) = ("Q", 2)
        case .addCurveToPoint: (command, pointCount) = ("C", 3)
        case .closeSubpath: (command, pointCount) = ("Z", 0)
        @unknown default: return
        }
        let points = UnsafeBufferPointer(start: element.pointee.points, count: pointCount)
        let coordinates = points.map { "\(shortNumber($0.x)) \(shortNumber($0.y))" }
        pathData += command + coordinates.joined(separator: " ")
    }
    return pathData
}

/// At most two decimals, and no zeros at the end.
func shortNumber(_ value: CGFloat) -> String {
    var number = String(format: "%.2f", Double(value))
    while number.hasSuffix("0") { number.removeLast() }
    if number.hasSuffix(".") { number.removeLast() }
    return number == "-0" ? "0" : number
}

func roundToHundredths(_ value: Double) -> Double {
    (value * 100).rounded() / 100
}

func fail(_ message: String, exitCode: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(exitCode)
}
