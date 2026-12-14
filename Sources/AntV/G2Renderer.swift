// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation

/// Renders AntV G2 charts into SVG, vector PDF and PNG artwork.
///
/// The SVG comes from ``engine``, which runs G2 in JavaScriptCore, and
/// Swift-VectorKit draws the PDF with the bundled font that measured the text.
/// Nothing runs in WebKit and all work happens off the main actor. Use
/// ``shared`` for a renderer shared by ``G2View`` and other callers, or create
/// an instance for a separate cache. The renderer's APIs are isolated to the
/// main actor, except ``svg(_:options:)``.
///
/// Keep one long-lived renderer for the life of the app: loading G2 is much
/// slower than rendering a chart. Call ``prewarm()`` early and ``reset()``
/// under memory pressure.
///
/// A chart is a G2 specification in JSON, as passed to G2's `chart.options`.
/// JavaScript functions can't be expressed in JSON; G2's string expressions
/// are interpreted, not compiled. External data, images and HTML are
/// rejected, so a chart can't run code or load anything; see
/// <doc:SecurityAndLimits>. Rendering is deterministic: the same source and
/// ``G2Options`` produce byte-identical SVG for a given ``engineVersion`` on
/// the same operating system.
///
/// ```swift
/// let artwork = try await G2Renderer.shared.render(#"{"type": "interval", "data": [{"a": "A", "b": 3}], "encode": {"x": "a", "y": "b"}}"#)
/// let pdf = artwork.pdf
/// ```
@MainActor public final class G2Renderer {
    /// The renderer used by ``G2View``.
    public static let shared = G2Renderer()
    /// The version of G2 bundled in this package (`@antv/g2`).
    public nonisolated static let g2Version = "5.4.8"
    /// The version of AntV's G rendering engine bundled with G2 (`@antv/g`).
    public nonisolated static let gVersion = "6.3.3"
    /// An opaque identifier of the rendering engine, stored in ``Artwork/engineVersion``.
    ///
    /// It changes whenever the bundled G2, G, fonts or this package's
    /// rendering change in a way that can alter output. Discard
    /// persisted artwork whose engine version differs from this value.
    public nonisolated static let engineVersion =
        engineVersion(g2: g2Version, g: gVersion, revision: ArtworkKey.currentRevision)
    /// The maximum source length, measured in Swift characters.
    public nonisolated static let maximumSourceLength = 1_000_000

    nonisolated static func engineVersion(g2: String, g: String, revision: Int) -> String {
        "g2-\(g2)+g-\(g)+swift-antv.\(revision)"
    }

    /// The JavaScriptCore engine that produces the SVG.
    public nonisolated let engine: G2Engine
    /// Where artwork is looked up before drawing and saved after.
    ///
    /// Replace it before rendering starts to share one memory or disk store
    /// across renderers and app launches. Requests answered from the renderer's
    /// own in-memory cache don't consult the store, and ``reset()`` doesn't empty it.
    public var store: any ArtworkStore

    /// Successful renders and rejected charts, keyed by source bytes and options.
    private let cache = ArtworkCache()

    /// Creates a renderer with its own in-memory cache.
    ///
    /// Prefer ``shared`` or one long-lived instance. Renderers share artwork
    /// only if they share a store.
    /// - Parameters:
    ///   - store: Storage for rendered artwork; a new in-memory store by default.
    ///   - engine: The JavaScriptCore engine for SVG.
    public init(store: any ArtworkStore = MemoryArtworkStore(), engine: G2Engine = .shared) {
        self.store = store
        self.engine = engine
    }

    // MARK: Cache

    /// Returns a cached result without starting a render.
    ///
    /// Only the renderer's in-memory cache is consulted, not the ``store``. A
    /// cached failure is a rejected chart; engine failures aren't cached.
    /// - Parameters:
    ///   - source: The exact chart source to look up.
    ///   - options: The options used for the render.
    /// - Returns: The cached success or failure, or `nil` when no entry exists.
    public func cached(_ source: String, options: G2Options = G2Options()) -> Result<Artwork, any Error>? {
        guard let job = try? Job(Request(source, options: options)) else { return nil }
        return cache.value(job.key)
    }

    /// Returns the persistent key for the artwork of `source` rendered with `options`.
    ///
    /// The renderer uses this key with its ``store``. Equal keys mean byte-identical SVG.
    /// - Parameters:
    ///   - source: The exact chart source.
    ///   - options: The render options.
    /// - Returns: The artwork's key; its ``ArtworkKey/digest`` suits a file name.
    /// - Throws: ``AntVError/invalidOptions(_:)`` if the ID prefix is invalid.
    public nonisolated static func artworkKey(_ source: String, options: G2Options = G2Options()) throws -> ArtworkKey {
        try ArtworkKey(source: source, options: options)
    }

    // MARK: Rendering

    /// Renders a chart into SVG, vector PDF and PNG-ready artwork.
    ///
    /// Results and rejected charts are cached by the exact UTF-8 bytes of the
    /// source and all options.
    /// - Parameters:
    ///   - source: The chart as a G2 specification in JSON.
    ///   - options: The size, theme and ID prefix.
    /// - Returns: The artwork at the chart's size.
    /// - Throws: ``AntVError`` for invalid input, invalid options or
    ///   rendering failures, or `CancellationError` when the task is cancelled.
    public func render(_ source: String, options: G2Options = G2Options()) async throws -> Artwork {
        try Task.checkCancellation()
        let job = try Job(Request(source, options: options))
        return try await resolve([job])[0].get()
    }

    /// One chart to render with ``render(batch:)``.
    public struct Request: Hashable, Sendable {
        /// The chart as a G2 specification in JSON.
        public var source: String
        /// The render options.
        public var options: G2Options

        /// Creates a request.
        /// - Parameters:
        ///   - source: The chart as a G2 specification in JSON.
        ///   - options: The render options.
        public init(_ source: String, options: G2Options = G2Options()) {
            self.source = source
            self.options = options
        }
    }

    /// Renders several charts in one turn of the renderer.
    ///
    /// Cached results and artwork in the ``store`` are returned without
    /// rendering. Results are in request order; one chart's failure doesn't
    /// affect the others.
    /// - Parameter batch: The charts to render.
    /// - Returns: The artwork or error for each request, in order.
    /// - Throws: `CancellationError` only.
    public func render(batch: [Request]) async throws -> [Result<Artwork, AntVError>] {
        try Task.checkCancellation()
        var results = [Result<Artwork, AntVError>?](repeating: nil, count: batch.count)
        var jobs: [(index: Int, job: Job)] = []
        for (index, request) in batch.enumerated() {
            do { jobs.append((index, try Job(request))) } catch let error as AntVError { results[index] = .failure(error) }
        }
        let resolved = try await resolve(jobs.map(\.job))
        for (entry, result) in zip(jobs, resolved) { results[entry.index] = result }
        return results.map { $0 ?? .failure(.engine("not rendered")) }
    }

    /// Renders a chart as SVG, from any thread.
    ///
    /// The same as ``G2Engine/svg(_:options:)`` on ``engine``, and the
    /// same SVG as ``Artwork/svg``.
    /// - Parameters:
    ///   - source: The chart as a G2 specification in JSON.
    ///   - options: The size, theme and ID prefix.
    /// - Returns: The SVG and its size in points.
    /// - Throws: ``AntVError``.
    public nonisolated func svg(_ source: String, options: G2Options = G2Options()) throws -> G2SVG {
        try engine.svg(source, options: options)
    }

    // MARK: Lifecycle

    /// Loads G2 in JavaScriptCore and the bundled fonts ahead of the first chart.
    ///
    /// Call this once, early, on a renderer you keep. Failures are ignored; a
    /// later render reports them.
    public func prewarm() async {
        let engine = engine
        await Task.detached(priority: .utility) {
            engine.prewarm()
            _ = AntVFonts.vectorFonts
        }.value
    }

    /// Empties the in-memory cache to reduce memory use.
    ///
    /// Call it when the system reports memory pressure. The ``store`` and the
    /// JavaScriptCore engine are kept.
    public func reset() {
        cache.removeAll()
    }

    // MARK: Implementation

    /// A validated request: the source, the options, the ID prefix and the keys.
    struct Job: Sendable {
        let source: String
        let options: G2Options
        let idPrefix: String
        let key: ArtworkCache.Key
        let artworkKey: ArtworkKey

        init(_ request: Request) throws {
            guard request.source.count <= G2Renderer.maximumSourceLength else { throw AntVError.tooLong }
            try request.options.validate()
            let bytes = Data(request.source.utf8)
            idPrefix = try request.options.resolvedIDPrefix(for: bytes)
            try G2Spec.validate(request.source)
            source = request.source
            options = request.options
            key = ArtworkCache.Key(source: bytes, options: request.options.digest + "|id=" + idPrefix)
            artworkKey = try ArtworkKey(source: request.source, options: request.options)
        }
    }

    /// Answers each job from the in-memory cache, the store, or by drawing.
    private func resolve(_ jobs: [Job]) async throws -> [Result<Artwork, AntVError>] {
        var results = [Result<Artwork, AntVError>?](repeating: nil, count: jobs.count)
        var missing: [Int] = []
        for (index, job) in jobs.enumerated() {
            if let hit = cache.value(job.key) {
                results[index] = Self.typed(hit)
            } else if let stored = await store.artwork(for: job.artworkKey) {
                cache.store(job.key, .success(stored))
                results[index] = .success(stored)
            } else {
                missing.append(index)
            }
            try Task.checkCancellation()
        }
        guard !missing.isEmpty else { return results.map { $0! } }

        // SVG in JavaScriptCore and PDF in VectorKit, off the main actor.
        let engine = engine
        let pending = missing.map { jobs[$0] }
        let drawn: [Result<Artwork, AntVError>] = await Task.detached(priority: Task.currentPriority) {
            pending.map { job in
                Result {
                    let drawing = try engine.render(job)
                    let pdf = try drawing.pdf()
                    return Artwork(pdf: pdf.data, svg: drawing.svg, size: drawing.size, engineVersion: Self.engineVersion)
                }.mapError { $0 as? AntVError ?? .engine(String(describing: $0)) }
            }
        }.value
        try Task.checkCancellation()

        for (index, result) in zip(missing, drawn) {
            let job = jobs[index]
            switch result {
            case .success(let artwork):
                cache.store(job.key, .success(artwork))
                await store.store(artwork, for: job.artworkKey)
            case .failure(.parse):
                cache.store(job.key, result.mapError { $0 as any Error })
            case .failure:
                break
            }
            results[index] = result
        }
        return results.map { $0 ?? .failure(.engine("not rendered")) }
    }

    /// Narrows a result to `AntVError`, wrapping any other error as an engine failure.
    private static func typed(_ result: Result<Artwork, any Error>) -> Result<Artwork, AntVError> {
        result.mapError { $0 as? AntVError ?? .engine(String(describing: $0)) }
    }
}
