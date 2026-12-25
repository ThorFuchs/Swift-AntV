// SPDX-License-Identifier: Apache-2.0
import DiagramKitWeb
import Foundation
@testable import AntV
import PDFKit
import Testing
import VectorKit

/// The notebook look: options, keys, fonts, SVG and PDF.
@MainActor @Suite(.serialized) struct Notebook {
    static var options: G2Options {
        var options = G2Options(idPrefix: "fixed")
        options.look = .notebook
        return options
    }

    @Test func theLookIsPartOfTheKeyAndOptional() throws {
        let plain = G2Options(idPrefix: "fixed")
        #expect(Self.options != plain && !plain.digest.contains("look"))
        #expect(try G2Renderer.artworkKey(Samples.bar.source, options: Self.options) != G2Renderer.artworkKey(Samples.bar.source, options: plain))
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("look"), "options of earlier versions and new ones read the same")
        #expect(try JSONDecoder().decode(G2Options.self, from: Data(json.utf8)).look == .normal)
        #expect(try JSONDecoder().decode(G2Options.self, from: JSONEncoder().encode(Self.options)) == Self.options)
    }

    @Test func drawsByHandWithoutTouchingTheNormalLook() async throws {
        let engine = G2Engine()
        let plain = G2Options(idPrefix: "fixed")
        let exact = try engine.svg(Samples.bar.source, options: plain)
        let drawn = try engine.svg(Samples.bar.source, options: Self.options)
        #expect(drawn.svg.contains(#"font-family="\#(WebNotebook.fontFamily)""#) && !exact.svg.contains(WebNotebook.fontFamily))
        #expect(try engine.svg(Samples.bar.source, options: plain) == exact, "the looks don't share measurements")
        #expect(try engine.svg(Samples.bar.source, options: Self.options) == drawn, "deterministic")
        #expect(XMLParser(data: Data(drawn.svg.utf8)).parse())
        let page = try #require(PDFDocument(data: try drawn.pdf().data)?.page(at: 0))
        #expect(page.string?.contains("Games sold") == true, "text stays text")
        let artwork = try await G2Renderer().render(Samples.bar.source, options: Self.options)
        #expect(artwork.svg == drawn.svg)
    }

    @Test func textWithoutAFamilyInheritsTheHandwritingFont() {
        #expect(SVGInspection.withDefaultFont(#"<svg width="1"><text>a</text><text font-family="X">b</text></svg>"#, family: "H")
            == #"<svg font-family="H" width="1"><text>a</text><text font-family="H">b</text></svg>"#)
    }

    @Test func theHandwritingFontIsDrawn() throws {
        let text = { (family: String) in
            #"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="40"><text x="5" y="25" font-size="20" font-family="\#(family)">Handwriting</text></svg>"#
        }
        let renderer = VectorRenderer(fonts: try #require(AntVFonts.notebookVectorFonts))
        let handwriting = try renderer.png(from: text(WebNotebook.fontFamily)).data
        #expect(try handwriting != renderer.png(from: text("No Such Font")).data, "VectorKit finds \(WebNotebook.fontFamily)")
    }
}
