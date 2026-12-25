// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Checks the engine's SVG: it contains only drawing elements that refer to
/// nothing outside themselves, and it has a size.
enum SVGInspection {
    /// The elements G's SVG renderer writes for G2 charts.
    static let elements: Set<String> = [
        "svg", "g", "defs", "title", "desc", "text", "tspan", "rect", "line", "path", "polygon", "polyline",
        "circle", "ellipse", "use", "linearGradient", "radialGradient", "stop", "pattern", "clipPath", "mask",
        "marker", "filter", "feGaussianBlur", "feColorMatrix", "feOffset", "feBlend", "feFlood", "feComposite",
        "feMerge", "feMergeNode", "feDropShadow", "feComponentTransfer", "feFuncR", "feFuncG", "feFuncB", "feFuncA",
    ]

    /// Checks `svg` and returns its size in points, or a reason it can't be returned.
    static func inspect(_ svg: String) -> Result<CGSize, AntVError> {
        let reader = Reader()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        guard parser.parse(), reader.failure == nil else {
            return .failure(.engine(reader.failure ?? "The SVG isn't well-formed: \(parser.parserError.map { String(describing: $0) } ?? "unknown error")"))
        }
        guard let width = reader.width, let height = reader.height, width.isFinite, height.isFinite, width > 0, height > 0 else {
            return .failure(.engine("The SVG has no size"))
        }
        return .success(CGSize(width: width, height: height))
    }

    /// Rewrites every `font-family` to `family`, so measurement and drawing use the same font.
    static func normalizeFonts(_ svg: String, family: String = AntVFonts.family) -> String {
        let pattern = try! NSRegularExpression(pattern: #"font-family="[^"]*""#)
        let range = NSRange(svg.startIndex..., in: svg)
        return pattern.stringByReplacingMatches(in: svg, range: range, withTemplate: #"font-family="\#(family)""#)
    }

    /// Sets every text in `family`, also titles and labels, on which G writes no
    /// `font-family`: those inherit it from the root element.
    static func withDefaultFont(_ svg: String, family: String) -> String {
        let named = normalizeFonts(svg, family: family)
        guard let root = named.range(of: "<svg ") else { return named }
        return named.replacingCharacters(in: root, with: #"<svg font-family="\#(family)" "#)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var failure: String?
        var width: Double?
        var height: Double?
        private var depth = 0

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            depth += 1
            guard failure == nil else { return }
            guard SVGInspection.elements.contains(name) else { return fail("The SVG contains a <\(name)> element") }
            if depth == 1 {
                guard name == "svg" else { return fail("The root element isn't <svg>") }
                width = Self.number(attributes["width"])
                height = Self.number(attributes["height"])
            }
            for (key, value) in attributes {
                let lower = key.lowercased()
                if lower.hasPrefix("on") { return fail("The SVG contains an event handler") }
                let compact = value.lowercased().filter { !$0.isWhitespace }
                if compact.contains("javascript:") || compact.contains("@import") || compact.contains("expression(") {
                    return fail("The SVG contains a script reference")
                }
                if (lower == "href" || lower == "xlink:href"), !compact.hasPrefix("#") {
                    return fail("The SVG refers to an external resource")
                }
                var rest = compact[...]
                while let range = rest.range(of: "url(") {
                    let after = rest[range.upperBound...].drop { $0 == "'" || $0 == "\"" }
                    if !after.hasPrefix("#") { return fail("The SVG refers to an external resource") }
                    rest = rest[range.upperBound...]
                }
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            depth -= 1
        }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            fail("The SVG contains a processing instruction")
        }

        private func fail(_ message: String) {
            if failure == nil { failure = message }
        }

        private static func number(_ value: String?) -> Double? {
            guard var value else { return nil }
            if value.hasSuffix("px") { value.removeLast(2) }
            return Double(value)
        }
    }
}
