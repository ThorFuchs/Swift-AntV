// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import AntV

@Suite("Engine")
struct EngineTests {
    let engine = G2Engine.shared

    @Test("Every sample renders to a checked SVG", arguments: Samples.all)
    func samplesRender(sample: Samples.Sample) throws {
        let drawing = try engine.svg(sample.source, options: G2Options(idPrefix: "t-"))
        #expect(drawing.svg.hasPrefix("<svg"))
        #expect(drawing.size == CGSize(width: 640, height: 480))
        #expect(!drawing.svg.contains(" style=\""))
        #expect(!drawing.svg.contains(#"font-family="sans-serif""#))
        let ids = drawing.svg.matches(of: /\sid="([^"]*)"/).map { String($0.output.1) }
        #expect(ids.allSatisfy { $0.hasPrefix("t-") })
    }

    @Test("Output is deterministic and independent of earlier renders")
    func determinism() throws {
        let first = try engine.svg(Samples.pie.source)
        _ = try engine.svg(Samples.sankey.source)
        _ = try engine.svg(Samples.jitter.source)
        #expect(try engine.svg(Samples.pie.source) == first)
        #expect(try G2Engine().svg(Samples.pie.source) == first)
        let jitter = try engine.svg(Samples.jitter.source)
        #expect(try G2Engine().svg(Samples.jitter.source) == jitter, "randomness is seeded per render")
    }

    @Test("The specification's size and the options' size")
    func sizes() throws {
        #expect(try engine.svg(Samples.bar.source, options: G2Options(width: 300, height: 200)).size == CGSize(width: 300, height: 200))
        let sized = #"{"type": "interval", "width": 400, "height": 250, "data": [{"a": "A", "b": 1}], "encode": {"x": "a", "y": "b"}}"#
        #expect(try engine.svg(sized).size == CGSize(width: 400, height: 250))
        #expect(throws: AntVError.self) { try engine.svg(Samples.bar.source, options: G2Options(width: 0)) }
        #expect(throws: AntVError.self) { try engine.svg(Samples.bar.source, options: G2Options(height: 100_000)) }
    }

    @Test("Expressions are evaluated without code generation")
    func expressions() throws {
        let drawing = try engine.svg(Samples.expression.source)
        #expect(drawing.svg.contains("3 units") && drawing.svg.contains("5 units"))
    }

    @Test("Themes change the drawing")
    func themes() throws {
        let light = try engine.svg(Samples.bar.source)
        let dark = try engine.svg(Samples.bar.source, options: G2Options(theme: .dark))
        #expect(light.svg != dark.svg)
        for theme in G2Theme.allCases { _ = try engine.svg(Samples.line.source, options: G2Options(theme: theme)) }
    }

    @Test("Invalid JSON and rejected values carry a position", arguments: [
        (#"{"type": "interval", "data": [1, 2,]}"#, 1, 36),
        (#"{"type": "interval", "data": {"type": "fetch", "value": "a.json"}}"#, 1, 39),
        ("{\n  \"type\": \"image\"\n}", 2, 11),
        (#"{"type": "interval", "style": {"src": "x"}}"#, 1, 32),
        (#"{"type": "interval", "data": [{"a": "https://example.com/x.png"}]}"#, 1, 37),
        (#"{"type": "wordCloud", "data": []}"#, 1, 10),
        (#"["not an object"]"#, 1, 1),
    ])
    func rejected(source: String, line: Int, column: Int) {
        do {
            _ = try engine.svg(source)
            Issue.record("expected a parse error")
        } catch AntVError.parse(let diagnostic) {
            #expect(diagnostic.line == line, "\(diagnostic)")
            #expect(diagnostic.column == column, "\(diagnostic)")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("G2's own errors are parse errors without a position")
    func g2Errors() {
        do {
            _ = try engine.svg(#"{"type": "noSuchMark", "data": []}"#)
            Issue.record("expected a parse error")
        } catch AntVError.parse(let diagnostic) {
            #expect(!diagnostic.message.isEmpty && diagnostic.line == nil)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("Text is measured with the bundled font")
    func measurement() {
        let regular = TextMeasurer.metrics(of: "Hello", font: "normal normal normal 14px sans-serif")
        let bold = TextMeasurer.metrics(of: "Hello", font: "normal normal bold 14px sans-serif")
        #expect(regular[0] > 20 && regular[0] < 60)
        #expect(bold[0] > regular[0])
        #expect(regular[3] > 10 && regular[4] > 2)
        #expect(AntVFonts.data.count == AntVFonts.Face.allCases.count)
    }

    @Test("PDF and PNG come from VectorKit with the bundled font")
    func vectorOutput() throws {
        let drawing = try engine.svg(Samples.donut.source)
        let pdf = try drawing.pdf()
        #expect(pdf.data.starts(with: Array("%PDF".utf8)))
        #expect(abs(pdf.size.width - drawing.size.width) < 0.5)
        let png = try drawing.png(scale: 2)
        #expect(abs(png.pixelWidth - Int(drawing.size.width * 2)) <= 1)
    }
}

@Suite("Output check")
struct InspectionTests {
    @Test("Scripts, handlers and external references are refused", arguments: [
        #"<svg width="10" height="10"><script>alert(1)</script></svg>"#,
        #"<svg width="10" height="10" onload="alert(1)"/>"#,
        #"<svg width="10" height="10"><image href="https://example.com/a.png"/></svg>"#,
        #"<svg width="10" height="10"><use href="https://example.com/a.svg#x"/></svg>"#,
        #"<svg width="10" height="10"><rect fill="url(https://example.com/#a)"/></svg>"#,
        #"<svg width="10" height="10"><foreignObject/></svg>"#,
        #"<svg width="10" height="10"><a href="https://example.com"><rect/></a></svg>"#,
        #"<?xml-stylesheet href="x.css"?><svg width="10" height="10"/>"#,
    ])
    func refused(svg: String) {
        guard case .failure = SVGInspection.inspect(svg) else { Issue.record("accepted: \(svg)"); return }
    }

    @Test("Drawings with internal references are accepted")
    func accepted() throws {
        let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><defs><clipPath id="c"><rect/></clipPath></defs><g clip-path="url(#c)"><use href="#c"/><text>Hi</text></g></svg>"##
        #expect(try SVGInspection.inspect(svg).get() == CGSize(width: 20, height: 10))
    }

    @Test("Font families are rewritten to the bundled one")
    func normalized() {
        #expect(SVGInspection.normalizeFonts(#"<text font-family="PingFang SC, sans-serif">a</text>"#) ==
            #"<text font-family="Liberation Sans">a</text>"#)
    }
}
