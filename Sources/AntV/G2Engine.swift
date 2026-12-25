// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import DiagramKitWeb
import JavaScriptCore

/// Renders AntV G2 charts to SVG in JavaScriptCore, from any thread.
///
/// The engine runs the bundled G2, with AntV's G and its SVG renderer, in one
/// long-lived JavaScript context without WebKit, a DOM or network access. A
/// small bundled script provides the drawing surface G needs, and text is
/// measured with CoreText in the bundled Liberation Sans. A lock serializes
/// calls, so one engine can be shared across tasks and threads.
///
/// ```swift
/// let chart = #"{"type": "interval", "data": [{"a": "A", "b": 3}, {"a": "B", "b": 5}], "encode": {"x": "a", "y": "b"}}"#
/// let drawing = try G2Engine.shared.svg(chart)
/// print(drawing.size, drawing.svg)
/// ```
///
/// JavaScriptCore has no execution deadline; ``G2Renderer/maximumSourceLength``
/// bounds a chart's data. See <doc:SecurityAndLimits>.
public final class G2Engine: @unchecked Sendable {
    /// The engine used by ``G2Renderer/shared`` and by default renderers.
    public static let shared = G2Engine()

    private let lock = NSLock()
    /// Guarded by `lock`.
    private var context: JSContext?
    /// Whether text is measured and drawn in the system's handwriting font.
    private let handwriting: Bool
    /// Lays out charts with the notebook look. G2 keeps what it measured, so
    /// another font needs another context. Guarded by `lock`.
    private var notebookEngine: G2Engine?

    /// The scripts evaluated in order when the context is created.
    static let scripts = ["prelude.js", "antv/antv.js", "host.js"]
    /// The most timer and animation-frame callbacks one render may run.
    static let maximumSteps = 1_000_000

    /// Creates an engine with its own JavaScript context, created on first use.
    public convenience init() { self.init(handwriting: false) }

    private init(handwriting: Bool) { self.handwriting = handwriting }

    /// The engine that lays out charts with `look`, created on first use.
    private func engine(for look: DiagramLook) -> G2Engine {
        guard look == .notebook, !handwriting, AntVFonts.notebookVectorFonts != nil else { return self }
        lock.lock()
        defer { lock.unlock() }
        if let notebookEngine { return notebookEngine }
        let engine = G2Engine(handwriting: true)
        notebookEngine = engine
        return engine
    }

    /// Renders a chart as SVG.
    ///
    /// The SVG is deterministic: the same source, options and bundled G2 give
    /// the same bytes on the same operating system.
    /// - Parameters:
    ///   - source: The chart as a G2 specification in JSON, as passed to `chart.options`.
    ///   - options: The size, theme and ID prefix.
    /// - Returns: The SVG and its size in points.
    /// - Throws: ``AntVError``.
    public func svg(_ source: String, options: G2Options = G2Options()) throws -> G2SVG {
        try render(G2Renderer.Job(G2Renderer.Request(source, options: options)))
    }

    /// Loads G2 ahead of the first chart. Failures are reported by the next render.
    func prewarm() {
        lock.lock()
        defer { lock.unlock() }
        _ = try? loadedContext()
    }

    /// Renders a validated job.
    func render(_ job: G2Renderer.Job) throws -> G2SVG {
        let drawing = try engine(for: job.options.look).layout(job)
        guard job.options.look == .notebook else { return drawing }
        do {
            return G2SVG(svg: try WebNotebook.shared.svg(drawing.svg), size: drawing.size)
        } catch {
            throw AntVError.engine(String(describing: error))
        }
    }

    /// Renders a validated job with exact lines, in this engine's font.
    private func layout(_ job: G2Renderer.Job) throws -> G2SVG {
        let value = try run(job)
        if let failure = value["failure"] as? String {
            throw AntVError.parse(AntVDiagnostic(message: failure))
        }
        guard let raw = value["svg"] as? String, !raw.isEmpty else { throw AntVError.engine("No SVG in the result") }
        let svg = handwriting ? SVGInspection.withDefaultFont(raw, family: WebNotebook.fontFamily) : SVGInspection.normalizeFonts(raw)
        let size = try SVGInspection.inspect(svg).get()
        guard size.width <= G2Options.maximumDimension, size.height <= G2Options.maximumDimension else {
            throw AntVError.parse(AntVDiagnostic(message: "The chart is larger than \(Int(G2Options.maximumDimension)) points"))
        }
        return G2SVG(svg: svg, size: size)
    }

    /// Runs the engine and returns its result object.
    private func run(_ job: G2Renderer.Job) throws -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        let context = try loadedContext()
        guard let function = context.objectForKeyedSubscript("g2Render"), !function.isUndefined else {
            self.context = nil
            throw AntVError.engine("g2Render is missing")
        }
        var options: [String: Any] = [
            "width": job.options.width,
            "height": job.options.height,
            "idPrefix": job.idPrefix,
        ]
        if let theme = job.options.theme { options["theme"] = theme.rawValue }
        let state: JSValue? = function.call(withArguments: [job.source, options])
        if let exception = context.exception {
            context.exception = nil
            throw AntVError.engine(exception.toString() ?? "JavaScript exception")
        }
        guard let state else { throw AntVError.engine("The render didn't start") }
        // JavaScriptCore runs promise jobs whenever a call from the host returns, so each step
        // runs one timer or animation frame and everything it queued.
        var steps = 0
        var idle = 0
        while state.objectForKeyedSubscript("done")?.toBool() != true {
            steps += 1
            guard steps <= Self.maximumSteps else {
                self.context = nil
                throw AntVError.engine("The render didn't complete")
            }
            let ran = context.evaluateScript("__runTimer()")?.toBool() ?? false
            if let exception = context.exception {
                context.exception = nil
                self.context = nil
                throw AntVError.engine(exception.toString() ?? "JavaScript exception")
            }
            idle = ran ? 0 : idle + 1
            if idle > 8 {
                self.context = nil
                throw AntVError.engine("The render stopped without a result")
            }
        }
        guard let value = state.objectForKeyedSubscript("result")?.toDictionary() as? [String: Any] else {
            throw AntVError.engine("The render returned no result")
        }
        return value
    }

    /// Call with `lock` held.
    private func loadedContext() throws -> JSContext {
        if let context { return context }
        let created: JSContext? = JSContext()
        guard let context = created else { throw AntVError.engine("Unable to create a JavaScript context") }
        let handwriting = handwriting
        let measure: @convention(block) (String, String) -> [Double] = { font, text in
            handwriting ? WebNotebook.measurer.metrics(of: text, font: font) : TextMeasurer.metrics(of: text, font: font)
        }
        context.setObject(measure, forKeyedSubscript: "__measureText" as NSString)
        // DiagramKitWeb's shared DOM, measured with the bundled fonts through `__measureText` above.
        do {
            try WebDOM.install(in: context)
        } catch {
            throw AntVError.engine("Loading dom.js: \(error)")
        }
        for path in Self.scripts {
            guard let url = Self.resource(path), let script = try? String(contentsOf: url, encoding: .utf8) else {
                throw AntVError.engine("A bundled script is missing: \(path)")
            }
            context.evaluateScript(script, withSourceURL: url)
            if let exception = context.exception {
                throw AntVError.engine("Loading \(path): \(exception.toString() ?? "exception")")
            }
        }
        self.context = context
        return context
    }

    static func resource(_ path: String) -> URL? {
        let url = Bundle.module.resourceURL?.appending(path: path)
        return url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }
}

/// A chart drawn as SVG, with its size.
public struct G2SVG: Equatable, Sendable {
    /// A standalone `svg` element without scripts, links or external
    /// references; its text uses Liberation Sans, or Noteworthy with the
    /// notebook look.
    public let svg: String
    /// The chart's size in points.
    public let size: CGSize

    /// Creates a drawing from SVG and its size.
    /// - Parameters:
    ///   - svg: The SVG markup.
    ///   - size: The size in points.
    public init(svg: String, size: CGSize) {
        self.svg = svg
        self.size = size
    }
}
