// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import DiagramKitWeb
import Foundation

/// A G2 theme that overrides the chart's own `theme.type`.
public enum G2Theme: String, Hashable, Sendable, Codable, CaseIterable {
    /// G2's default light theme.
    case light
    /// G2's dark theme, with light text and lines.
    case dark
    /// G2's classic light theme.
    case classic
    /// G2's classic dark theme.
    case classicDark
    /// G2's academic theme, in greys.
    case academy
}

/// Options that control how ``G2Renderer`` renders a chart.
///
/// The chart's own `width` and `height` take precedence over ``width`` and
/// ``height``. Rendering is deterministic: the same source, options and
/// ``G2Renderer/engineVersion`` produce byte-identical SVG on the same
/// operating system. All options are part of the cache key.
///
/// ```swift
/// var options = G2Options(width: 480, height: 320, theme: .dark)
/// options.idPrefix = "chart-2"
/// ```
public struct G2Options: Hashable, Sendable, Codable {
    /// The chart's width in points when the specification doesn't set one.
    public var width: Double
    /// The chart's height in points when the specification doesn't set one.
    public var height: Double
    /// The theme, or `nil` for the chart's own theme (G2's light theme by default).
    public var theme: G2Theme?
    /// The prefix for every `id` in the SVG and every reference to one, or
    /// `nil` to derive one from the source and options.
    ///
    /// Give each chart that is embedded inline in the same HTML page its own
    /// prefix. A prefix has 1 to 64 ASCII letters, digits, `-` or `_`, and
    /// starts with a letter; see ``isValidIDPrefix(_:)``. The derived prefix is
    /// `g2-` followed by 16 hexadecimal digits and `-`.
    public var idPrefix: String?
    /// Whether lines and areas are exact or drawn as in a notebook. Defaults to `.normal`.
    ///
    /// The notebook look draws wavering lines and hatched areas on the same
    /// layout, in the system's handwriting font, Noteworthy, instead of the
    /// bundled one. Areas stay plain where hatching would harm reading, such as
    /// under light text and in heat maps.
    public var look: DiagramLook {
        get { storedLook ?? .normal }
        set { storedLook = newValue == .normal ? nil : newValue }
    }
    /// Nil for the normal look, so options encoded without a look still decode.
    private var storedLook: DiagramLook?

    private enum CodingKeys: String, CodingKey {
        case width, height, theme, idPrefix
        case storedLook = "look"
    }

    /// The largest width or height of a chart, in points.
    public static let maximumDimension: Double = 8_192

    /// Creates render options.
    /// - Parameters:
    ///   - width: The width in points when the specification doesn't set one.
    ///   - height: The height in points when the specification doesn't set one.
    ///   - theme: The theme, or `nil` for the chart's own.
    ///   - idPrefix: The SVG ID prefix, or `nil` to derive one from the input.
    public init(width: Double = 640, height: Double = 480, theme: G2Theme? = nil, idPrefix: String? = nil) {
        self.width = width
        self.height = height
        self.theme = theme
        self.idPrefix = idPrefix
    }

    /// Returns whether a string can be used as ``idPrefix``.
    ///
    /// A valid prefix has 1 to 64 characters from `A`–`Z`, `a`–`z`, `0`–`9`,
    /// `-` and `_`, and starts with a letter.
    /// - Parameter prefix: The candidate prefix.
    /// - Returns: `true` if the renderer accepts the prefix.
    public static func isValidIDPrefix(_ prefix: String) -> Bool {
        let scalars = prefix.unicodeScalars
        guard (1...64).contains(scalars.count), let first = scalars.first, first.isASCII,
              CharacterSet.letters.contains(first) else { return false }
        return scalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }

    /// Throws ``AntVError/invalidOptions(_:)`` unless the size is finite, positive and within ``maximumDimension``.
    func validate() throws {
        for (name, value) in [("width", width), ("height", height)] {
            guard value.isFinite, value >= 1, value <= Self.maximumDimension else {
                throw AntVError.invalidOptions("The \(name) must be between 1 and \(Int(Self.maximumDimension)) points")
            }
        }
    }

    /// The options without the ID prefix, in a stable textual form.
    var digest: String {
        "v1|w=\(width)|h=\(height)|theme=\(theme?.rawValue ?? "-")"
            + (look == .notebook ? "|look=notebook.\(WebNotebook.version)" : "")
    }

    /// The ID prefix for a render of `source`: the explicit one, or one derived from the source and options.
    func resolvedIDPrefix(for source: Data) throws -> String {
        if let idPrefix {
            guard Self.isValidIDPrefix(idPrefix) else {
                throw AntVError.invalidOptions("The ID prefix must be 1 to 64 ASCII letters, digits, - or _, starting with a letter")
            }
            return idPrefix
        }
        var hash = SHA256()
        hash.update(data: source)
        hash.update(data: Data(digest.utf8))
        let hex = hash.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
        return "g2-\(hex)-"
    }
}
