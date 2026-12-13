# Rendering and export

Produce SVG off the main actor, and PDF and PNG with the bundled font.

## SVG from any thread

``G2Engine`` is `Sendable` and serializes its calls, so
``G2Engine/svg(_:options:)`` can run in any task. The result, ``G2SVG``, has
the SVG and its size in points.

```swift
import AntV

func drawings(of charts: [String]) async throws -> [G2SVG] {
    try await Task.detached {
        try charts.map { try G2Engine.shared.svg($0, options: G2Options(theme: .dark)) }
    }.value
}
```

## Size and theme

A chart's size comes from its own `width` and `height`, or from
``G2Options/width`` and ``G2Options/height``. ``G2Options/theme`` overrides
the chart's `theme.type`. Animations are always off.

## PDF and PNG

``G2SVG/pdf(renderer:)`` and ``G2SVG/png(scale:renderer:)`` draw the SVG with
Swift-VectorKit, with the bundled Liberation Sans, the font that measured the
text for G2's layout, so labels fit the space G2 gave them. ``Artwork`` holds
the same PDF, and ``Artwork/png(scale:)`` rasterizes it.

## Determinism

The same source and ``G2Options`` give byte-identical SVG for a given
``G2Renderer/engineVersion`` on the same operating system: the clock is
fixed, randomness (jitter and similar transforms) is seeded for each render,
the font is bundled, and IDs are renumbered under ``G2Options/idPrefix``.
