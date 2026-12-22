// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AntV
import CoreGraphics
import Foundation
import Testing

/// The example catalogue in `Examples/Catalog`: the manifest is complete and
/// every example renders, in the light and the dark theme, at its size.
@Suite struct Catalog {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Examples/Catalog")
    static let tiers = ["simple", "advanced", "showcase"]

    struct Manifest: Decodable {
        let schemaVersion: Int
        let engine: String
        let tiers: [String]
        let types: [Kind]
    }

    struct Kind: Decodable {
        let id: String
        let title: String
        let symbol: String
        let summary: String
        let examples: [Example]
    }

    struct Example: Decodable, Sendable, CustomTestStringConvertible {
        let file: String
        let tier: String?
        let title: String
        let summary: String
        let features: [String]
        let darkSafe: Bool
        let size: [Double]?
        var testDescription: String { file }
    }

    static func manifest() throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: root.appending(path: "catalog.json")))
    }

    /// Every listed example; empty if the manifest can't be read, which `manifestIsComplete` reports.
    static let examples: [Example] = (try? manifest().types.flatMap(\.examples)) ?? []

    @Test func manifestIsComplete() throws {
        let manifest = try Self.manifest()
        #expect(manifest.schemaVersion == 1)
        #expect(manifest.engine == "antv")
        #expect(manifest.tiers == Self.tiers)
        #expect(Set(manifest.types.map(\.id)).count == manifest.types.count, "type IDs are unique")
        var listed = Set<String>()
        for kind in manifest.types {
            #expect(!kind.title.isEmpty && !kind.symbol.isEmpty && !kind.summary.isEmpty, "\(kind.id)")
            #expect(kind.examples.prefix(Self.tiers.count).map(\.tier) == Self.tiers.map(Optional.some), "\(kind.id) has one simple, advanced and showcase example")
            #expect(kind.examples.dropFirst(Self.tiers.count).allSatisfy { $0.tier == nil }, "\(kind.id) lists its variations after the tiers")
            for example in kind.examples {
                #expect(listed.insert(example.file).inserted, "\(example.file) is listed once")
                #expect(example.file.hasPrefix("\(kind.id)/\(example.tier ?? "variation")-") && example.file.hasSuffix(".json"), "\(example.file)")
                #expect((2...6).contains(example.features.count), "\(example.file)")
                #expect(!example.title.isEmpty && !example.summary.isEmpty, "\(example.file)")
                #expect(example.size.map { $0.count == 2 && $0.allSatisfy { $0 > 0 } } ?? true, "\(example.file)")
                #expect(FileManager.default.fileExists(atPath: Self.root.appending(path: example.file).path), "\(example.file) exists")
            }
        }
        let files = try #require(FileManager.default.enumerator(atPath: Self.root.path)).compactMap { $0 as? String }
            .filter { $0.hasSuffix(".json") && $0 != "catalog.json" }
        #expect(Set(files) == listed, "every example file is listed")
        #expect(listed.count == Self.examples.count)
    }

    @MainActor @Test(arguments: Catalog.examples)
    func exampleRenders(_ example: Example) async throws {
        let source = try String(contentsOf: Self.root.appending(path: example.file), encoding: .utf8)
        let size = example.size ?? [760, 480]
        let renderer = G2Renderer(store: MemoryArtworkStore())
        for theme in [nil, G2Theme.dark] {
            let options = G2Options(width: size[0], height: size[1], theme: theme, idPrefix: "catalog")
            let artwork = try await renderer.render(source, options: options)
            #expect(artwork.pdf.starts(with: Array("%PDF".utf8)), "\(example.file)")
            #expect(artwork.svg.hasPrefix("<svg") && artwork.svg.contains("<path"), "\(example.file)")
            let ids = artwork.svg.matches(of: /\sid="([^"]*)"/).map { String($0.output.1) }
            #expect(Set(ids).count == ids.count, "\(example.file) has unique IDs")
            #expect(abs(artwork.size.width - size[0]) < 1 && abs(artwork.size.height - size[1]) < 1, "\(example.file)")
        }
    }
}
#endif
