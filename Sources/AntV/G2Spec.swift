// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

/// Checks a G2 chart specification before it reaches the engine.
///
/// The source must be one strict JSON object (RFC 8259), parsed by
/// [Swift-JSON](https://github.com/thorfuchs/Swift-JSON) with finite limits.
/// JSON can't contain JavaScript functions, so no chart can run code; G2's
/// string expressions (`"{a.value * 2}"`) are interpreted by G2's own parser.
/// Duplicate keys are rejected, so the engine never has to pick one of two
/// values. Keys that load images or inject markup, `type` values that fetch
/// data or need a real canvas, and strings that refer to an external resource
/// are rejected anywhere. Errors carry the UTF-16 offset of the problem.
enum G2Spec {
    /// The deepest nesting of objects and arrays accepted.
    static let maximumDepth = 128

    /// URL schemes and prefixes that refer to a resource outside the chart.
    static let externalPrefixes = ["http:", "https:", "file:", "ftp:", "blob:", "javascript:", "vbscript:", "//"]

    /// Keys that load images, inject markup or links, or need a JavaScript function.
    static let rejectedKeys: [String: String] = [
        "src": "Images aren't allowed in a chart",
        "imageMask": "Image masks aren't allowed in a chart",
        "url": "External data and images aren't allowed in a chart; use inline values",
        "href": "Links aren't allowed in a chart",
        "innerHTML": "HTML isn't allowed in a chart",
        "render": "Custom render functions aren't available; a chart is data",
    ]

    /// `type` values that fetch data, draw images or HTML, need a real canvas
    /// or a JavaScript function.
    static let rejectedTypes: [String: String] = [
        "fetch": "Fetching data isn't allowed; put the values inline",
        "custom": "Custom data connectors need a JavaScript function, which a chart can't contain",
        "image": "Image marks aren't supported",
        "html": "HTML marks aren't supported",
        "shape": "Custom shape marks need a JavaScript function, which a chart can't contain",
        "heatmap": "Heatmap marks need a canvas and aren't supported; use a cell mark",
        "wordCloud": "Word clouds need a canvas and aren't supported",
    ]

    /// The parser limits: Swift-JSON's balanced profile with the chart depth bound
    /// and the offline work quotas, so a data-heavy chart up to
    /// ``G2Renderer/maximumSourceLength`` parses.
    static let parsingOptions: JSONParsingOptions = {
        var limits = JSONLimits.balanced
        limits[.maxDepth] = UInt64(maximumDepth)
        limits[.workUnits] = JSONLimits.offline[.workUnits]
        limits[.numericWorkUnits] = JSONLimits.offline[.numericWorkUnits]
        return JSONParsingOptions(limits: limits)
    }()

    /// Throws ``AntVError/parse(_:)`` with a position if `source` isn't an acceptable chart.
    static func validate(_ source: String) throws {
        let data = Data(source.utf8)
        let root: JSON
        do {
            root = try JSON.parse(data, options: parsingOptions)
        } catch let failure as JSONFailure {
            throw failed(message(for: failure), byteOffset: failure.location.map { Int($0.byteOffset) }, in: source)
        }
        guard case .object = root else {
            let start = source.utf8.firstIndex { ![0x20, 0x09, 0x0A, 0x0D].contains($0) } ?? source.utf8.startIndex
            throw failed("The chart must be a JSON object with a G2 specification",
                         byteOffset: source.utf8.distance(from: source.utf8.startIndex, to: start), in: source)
        }
        var path: [JSONLocationComponent] = []
        guard let violation = firstViolation(in: root, path: &path) else { return }
        // The plain parse keeps no positions; parse again with a source map only to place the error.
        let span = try? JSONParser(options: parsingOptions).parseDocument(data).sourceMap?
            .span(at: violation.path, kind: violation.kind)
        throw failed(violation.message, byteOffset: span.map { Int($0.start) }, in: source)
    }

    /// Whether a string value refers to a resource outside the chart.
    ///
    /// `data:` counts only when a media type or a comma follows, so text such as
    /// "Data: 2026" stays allowed.
    static func isExternalReference(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if externalPrefixes.contains(where: text.hasPrefix) || text.contains("url(") { return true }
        guard text.hasPrefix("data:") else { return false }
        let rest = text.dropFirst(5)
        return rest.hasPrefix(",") || rest.prefix(while: { $0 != ";" && $0 != "," }).contains("/")
    }

    /// A rejected string or key and where it is.
    struct Violation {
        let message: String
        let path: [JSONLocationComponent]
        let kind: JSONSourceMap.Entry.Kind
    }

    /// The first rejected string or key in document order.
    static func firstViolation(in value: JSON, path: inout [JSONLocationComponent]) -> Violation? {
        switch value {
        case .string(let text) where isExternalReference(text):
            return Violation(message: "External resources aren't allowed in a chart: \"\(text.prefix(60))\"", path: path, kind: .value)
        case .object(let object):
            for member in object {
                path.append(.key(member.key))
                defer { path.removeLast() }
                if let message = rejectedKeys[member.key.string] {
                    return Violation(message: message + ": \"\(member.key.string)\"", path: path, kind: .memberKey)
                }
                if member.key.string == "type", case .string(let type) = member.value, let message = rejectedTypes[type] {
                    return Violation(message: message + ": \"\(type)\"", path: path, kind: .value)
                }
                if let found = firstViolation(in: member.value, path: &path) { return found }
            }
        case .array(let items):
            for (index, item) in items.enumerated() {
                path.append(.index(index))
                defer { path.removeLast() }
                if let found = firstViolation(in: item, path: &path) { return found }
            }
        default:
            break
        }
        return nil
    }

    /// A readable message for a Swift-JSON parse failure.
    static func message(for failure: JSONFailure) -> String {
        switch failure.code {
        case .invalidSyntax: "Invalid JSON; a chart can't contain functions, comments or trailing commas"
        case .invalidUTF8: "Invalid Unicode in a string"
        case .invalidNumber: "Invalid number"
        case .duplicateKey: "Duplicate key in an object"
        case .unexpectedEOF: "Unexpected end of the chart"
        case .trailingData: "Unexpected content after the JSON object"
        case .limitExceeded, .counterOverflow:
            failure.resource?.metric == .maxDepth
                ? "The chart is nested too deeply"
                : "The chart exceeds a size limit (\(failure.resource?.metric.rawValue ?? "unknown"))"
        default: "Invalid JSON (\(failure.code.rawValue))"
        }
    }

    /// A parse error at a UTF-8 byte offset, converted to UTF-16.
    static func failed(_ message: String, byteOffset: Int?, in source: String) -> AntVError {
        .parse(AntVDiagnostic(message: message, utf16Offset: byteOffset.map { utf16Offset(ofByte: $0, in: source) }, in: source))
    }

    /// The UTF-16 offset of the scalar that contains UTF-8 byte `byte`.
    static func utf16Offset(ofByte byte: Int, in source: String) -> Int {
        var bytes = 0
        var units = 0
        for scalar in source.unicodeScalars {
            bytes += UTF8.width(scalar)
            if bytes > byte { break }
            units += UTF16.width(scalar)
        }
        return units
    }
}
