// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
@testable import AntV
import Testing

@MainActor @Suite(.serialized) struct Rendering {
    @Test func rendersPDFAndSVGAtTheLaidOutSize() async throws {
        let renderer = G2Renderer()
        let options = G2Options(idPrefix: "fixed")
        let artwork = try await renderer.render(Samples.bar.source, options: options)
        #expect(artwork.pdf.starts(with: Array("%PDF".utf8)))
        let drawing = try renderer.svg(Samples.bar.source, options: options)
        #expect(artwork.svg == drawing.svg, "the PDF's SVG is the engine's")
        #expect(artwork.size == drawing.size && artwork.baseline == drawing.size.height)
        let page = try #require(PDFDocument(data: artwork.pdf)?.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        #expect(abs(box.width - drawing.size.width) < 1 && abs(box.height - drawing.size.height) < 1)
        #expect(page.string?.contains("Games sold") == true, "text is vector text in the PDF")
        #expect(artwork.engineVersion == G2Renderer.engineVersion)
        #expect(G2Renderer.engineVersion == "g2-\(G2Renderer.g2Version)+g-\(G2Renderer.gVersion)+swift-antv.\(ArtworkKey.currentRevision)")
    }

    @Test func everySampleRenders() async throws {
        let renderer = G2Renderer()
        let results = try await renderer.render(batch: Samples.all.map { G2Renderer.Request($0.source) })
        for (sample, result) in zip(Samples.all, results) {
            let artwork = try result.get()
            #expect(artwork.page != nil, "\(sample.name)")
        }
    }

    @Test func resultsAreCachedAndStored() async throws {
        let store = MemoryArtworkStore()
        let renderer = G2Renderer(store: store)
        let first = try await renderer.render(Samples.rose.source)
        #expect(try await renderer.render(Samples.rose.source) === first)
        #expect(try renderer.cached(Samples.rose.source)?.get() === first)
        let key = try G2Renderer.artworkKey(Samples.rose.source)
        #expect(await store.artwork(for: key) === first)
        renderer.reset()
        #expect(renderer.cached(Samples.rose.source) == nil)
        #expect(try await renderer.render(Samples.rose.source) === first, "the store keeps artwork across a reset")
        let other = G2Renderer(store: store)
        #expect(try await other.render(Samples.rose.source) === first, "renderers that share a store share artwork")
    }

    @Test func batchKeepsOrderAndIsolatesFailures() async throws {
        let renderer = G2Renderer()
        let invalid = #"{"type": "noSuchMark", "data": []}"#
        let fetch = #"{"type": "line", "data": {"type": "fetch", "value": "a.csv"}}"#
        let results = try await renderer.render(batch: [
            G2Renderer.Request(Samples.treemap.source),
            G2Renderer.Request(invalid),
            G2Renderer.Request(fetch),
            G2Renderer.Request(Samples.treemap.source, options: G2Options(idPrefix: "1x")),
            G2Renderer.Request(Samples.boxplot.source, options: G2Options(theme: .dark)),
        ])
        #expect(results.count == 5)
        #expect(try results[0].get().svg.contains("<path"))
        if case .failure(.parse) = results[1] {} else { Issue.record("expected a G2 error") }
        if case .failure(.parse(let diagnostic)) = results[2] { #expect(diagnostic.line == 1 && diagnostic.column == 35) } else { Issue.record("expected a rejected fetch") }
        if case .failure(.invalidOptions) = results[3] {} else { Issue.record("expected invalidOptions") }
        #expect(try results[4].get().page != nil)
        #expect(try await renderer.render(batch: []).isEmpty)
        // Charts the engine rejects are cached; those rejected before it are checked again, which is cheap.
        if case .failure(AntVError.parse)? = renderer.cached(invalid) {} else { Issue.record("rejected charts are cached") }
        #expect(renderer.cached(fetch) == nil)
    }

    @Test func darkThemeChangesTheDrawing() async throws {
        let renderer = G2Renderer()
        let light = try await renderer.render(Samples.line.source)
        let dark = try await renderer.render(Samples.line.source, options: G2Options(theme: .dark))
        #expect(light.svg != dark.svg)
    }

    @Test func prewarmThenRender() async throws {
        let renderer = G2Renderer(engine: G2Engine())
        await renderer.prewarm()
        await renderer.prewarm()
        _ = try await renderer.render(Samples.area.source)
    }

    @Test func tooLongSourceIsRejected() async {
        let renderer = G2Renderer()
        let source = "[" + String(repeating: "1,", count: G2Renderer.maximumSourceLength / 2) + "1]"
        await #expect(throws: AntVError.tooLong) { try await renderer.render(source) }
    }

    @Test func cancellationIsPreserved() async throws {
        let renderer = G2Renderer()
        let task = Task { @MainActor in try await renderer.render(Samples.stacked.source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func pngAndCodable() async throws {
        let artwork = try await G2Renderer.shared.render(Samples.grouped.source)
        let png = try artwork.png(scale: 2)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == Int((artwork.size.width * 2).rounded(.up)))
        #expect(abs((properties[kCGImagePropertyDPIWidth] as? Double ?? 0) - 144) < 0.5)
        for scale in [0, -1, CGFloat.nan, 10_000] {
            do {
                _ = try artwork.png(scale: scale)
                Issue.record("accepted scale \(scale)")
            } catch AntVError.invalidOptions {}
        }
        let decoded = try JSONDecoder().decode(Artwork.self, from: JSONEncoder().encode(artwork))
        #expect(decoded.svg == artwork.svg && decoded.pdf == artwork.pdf && decoded.size == artwork.size)
    }

    @Test func optionsAndKeys() throws {
        #expect(G2Options.isValidIDPrefix("a-1_b"))
        #expect(!G2Options.isValidIDPrefix("1a") && !G2Options.isValidIDPrefix("") && !G2Options.isValidIDPrefix("a b"))
        let key = try G2Renderer.artworkKey(Samples.bar.source)
        #expect(key.idPrefix.hasPrefix("g2-") && key.digest.count == 64)
        #expect(try G2Renderer.artworkKey(Samples.bar.source, options: G2Options(theme: .dark)) != key)
        #expect(try G2Renderer.artworkKey(Samples.bar.source, options: G2Options(width: 300)) != key)
        #expect(key.engineVersion == G2Renderer.engineVersion)
        #expect(throws: AntVError.self) { try G2Renderer.artworkKey(Samples.bar.source, options: G2Options(idPrefix: "no space")) }
    }

    @Test func viewTitleForVoiceOver() {
        #expect(G2View.title(of: Samples.bar.source) == "Games sold")
        #expect(G2View.title(of: #"{"title": {"title": "Sales"}}"#) == "Sales")
        #expect(G2View.title(of: Samples.line.source) == nil)
    }
}

/// Prints cold and warm render times when `SWIFT_ANTV_BENCHMARK` is set.
@MainActor @Suite(.serialized) struct RenderBenchmark {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_ANTV_BENCHMARK"] != nil))
    func measureColdAndWarmRendering() async throws {
        let clock = ContinuousClock()
        func milliseconds(_ duration: Duration) -> String {
            String(format: "%.1f ms", Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15)
        }
        var lines: [String] = []
        let engine = G2Engine()
        var start = clock.now
        _ = try engine.svg(Samples.bar.source)
        lines.append("cold SVG (JavaScriptCore context + G2 + bar chart): \(milliseconds(start.duration(to: clock.now)))")
        for sample in Samples.all {
            start = clock.now
            _ = try engine.svg(sample.source, options: G2Options(theme: .dark))
            lines.append("warm SVG, \(sample.name): \(milliseconds(start.duration(to: clock.now)))")
        }
        let drawing = try engine.svg(Samples.grouped.source)
        start = clock.now
        _ = try drawing.pdf()
        lines.append("PDF of the grouped bar chart (VectorKit): \(milliseconds(start.duration(to: clock.now)))")
        let renderer = G2Renderer(engine: G2Engine())
        start = clock.now
        await renderer.prewarm()
        lines.append("prewarm(): \(milliseconds(start.duration(to: clock.now)))")
        start = clock.now
        _ = try await renderer.render(batch: Samples.all.map { G2Renderer.Request($0.source) })
        lines.append("warm batch of \(Samples.all.count) charts (SVG + PDF): \(milliseconds(start.duration(to: clock.now)))")
        start = clock.now
        _ = try await renderer.render(batch: Samples.all.map { G2Renderer.Request($0.source) })
        lines.append("cache hits for \(Samples.all.count) charts: \(milliseconds(start.duration(to: clock.now)))")
        print("SWIFT_ANTV_BENCHMARK\n" + lines.joined(separator: "\n"))
    }
}
