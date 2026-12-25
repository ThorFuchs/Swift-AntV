// SPDX-License-Identifier: Apache-2.0
import CoreText
import DiagramKitWeb
import Foundation
import VectorKit

/// The bundled Liberation Sans, which both measures text for G2's layout and
/// draws it in PDF and PNG, so labels always fit the space G2 gave them.
///
/// Every family in a chart resolves to Liberation Sans, and the SVG names it,
/// so other renderers draw the same font when it's installed.
enum AntVFonts {
    enum Face: Int, CaseIterable {
        case regular, bold, italic, boldItalic

        var file: String {
            switch self {
            case .regular: "LiberationSans-Regular.ttf"
            case .bold: "LiberationSans-Bold.ttf"
            case .italic: "LiberationSans-Italic.ttf"
            case .boldItalic: "LiberationSans-BoldItalic.ttf"
            }
        }
    }

    static let family = "Liberation Sans"

    /// The font data in `Face` order; empty if the resources are missing.
    static let data: [Data] = Face.allCases.compactMap { face in
        G2Engine.resource("fonts/" + face.file).flatMap { try? Data(contentsOf: $0) }
    }

    /// CoreText descriptors in `Face` order. Descriptors are immutable and safe to share.
    nonisolated(unsafe) static let descriptors: [CTFontDescriptor] = data.compactMap { CTFontManagerCreateFontDescriptorFromData($0 as CFData) }

    /// The VectorKit font set for PDF and PNG, with Liberation Sans for every family.
    static let vectorFonts: Result<VectorFontSet, AntVError> = {
        guard data.count == Face.allCases.count else { return .failure(.engine("The bundled fonts are missing")) }
        do {
            return .success(try VectorFontSet(fonts: data, sansSerif: Face.regular.rawValue, serif: Face.regular.rawValue,
                                              monospace: Face.regular.rawValue))
        } catch {
            return .failure(.engine("The bundled fonts can't be loaded: \(error)"))
        }
    }()

    /// The bundled fonts and the system's handwriting font, for the notebook
    /// look; nil where the system has no such font or doesn't let the app read
    /// it. The look then keeps the bundled fonts, for measuring and drawing.
    static let notebookVectorFonts: VectorFontSet? = WebNotebook.fontData.flatMap { handwriting in
        guard data.count == Face.allCases.count else { return nil }
        return try? VectorFontSet(fonts: data + [handwriting], sansSerif: Face.regular.rawValue, serif: Face.regular.rawValue,
                                  monospace: Face.regular.rawValue)
    }

    /// The font set that measured the text of `svg`.
    static func vectorFonts(for svg: String) throws -> VectorFontSet {
        if svg.contains(#"font-family="\#(WebNotebook.fontFamily)""#), let fonts = notebookVectorFonts { return fonts }
        return try vectorFonts.get()
    }

    /// The face for a weight and style.
    static func face(bold: Bool, italic: Bool) -> Face {
        switch (bold, italic) {
        case (false, false): .regular
        case (true, false): .bold
        case (false, true): .italic
        case (true, true): .boldItalic
        }
    }
}

/// Measures text with CoreText in the bundled fonts, for G's offscreen canvas.
enum TextMeasurer {
    private static let lock = NSLock()
    /// Guarded by `lock`. Fonts by CSS font string.
    nonisolated(unsafe) private static var fonts: [String: CTFont] = [:]

    /// `[width, inkAscent, inkDescent, fontAscent, fontDescent]` of `text` in the CSS `font`, in points.
    static func metrics(of text: String, font css: String) -> [Double] {
        let font = self.font(for: css)
        let fontAscent = Double(CTFontGetAscent(font))
        let fontDescent = Double(CTFontGetDescent(font))
        guard !text.isEmpty else { return [0, 0, 0, fontAscent, fontDescent] }
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attributed)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let values = [width, Double(ink.maxY), Double(-ink.minY), fontAscent, fontDescent]
        return values.map { $0.isFinite ? $0 : 0 }
    }

    /// The CoreText font for a CSS font shorthand such as `italic bold 14px sans-serif`, cached.
    static func font(for css: String) -> CTFont {
        lock.lock()
        defer { lock.unlock() }
        if let cached = fonts[css] { return cached }
        let parsed = parse(css)
        let face = AntVFonts.face(bold: parsed.bold, italic: parsed.italic)
        let font: CTFont = if AntVFonts.descriptors.indices.contains(face.rawValue) {
            CTFontCreateWithFontDescriptor(AntVFonts.descriptors[face.rawValue], parsed.size, nil)
        } else {
            CTFontCreateWithName("Helvetica" as CFString, parsed.size, nil)
        }
        if fonts.count > 512 { fonts.removeAll() }
        fonts[css] = font
        return font
    }

    /// Parses `[style] [weight] <size>px family[, family…]`.
    static func parse(_ css: String) -> (size: CGFloat, bold: Bool, italic: Bool, family: String) {
        let tokens = css.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var size: CGFloat = 12
        var bold = false
        var italic = false
        var familyStart = tokens.count
        for (index, token) in tokens.enumerated() {
            let lower = token.lowercased()
            if lower.hasSuffix("px"), let value = Double(lower.dropLast(2)), value.isFinite, value > 0 {
                size = CGFloat(min(value, 1_000))
                familyStart = index + 1
                break
            }
            if lower == "bold" || lower == "bolder" || (Int(lower).map { $0 >= 600 } ?? false) { bold = true }
            if lower == "italic" || lower == "oblique" { italic = true }
        }
        let rest = tokens[min(familyStart, tokens.count)...].joined(separator: " ")
        let first = rest.split(separator: ",").first.map(String.init) ?? ""
        let family = first.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return (size, bold, italic, family.isEmpty ? "sans-serif" : family)
    }
}
