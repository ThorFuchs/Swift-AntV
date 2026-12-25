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

The chart's theme, from the options or the chart itself, also reaches the
views and marks inside composite nodes (`spaceFlex`, `spaceLayer`,
`repeatMatrix`, facets), which G2 would otherwise draw in the light theme;
a child's own `theme` takes precedence. In the `dark` and `classicDark`
themes, text marks and the titles of continuous legends get the theme's light
text colour, unless the chart sets one.

## The notebook look

Set ``G2Options/look`` to `.notebook` for wavering lines and hatched areas on the
same layout:

```swift
var options = G2Options()
options.look = .notebook
```

Text is measured and drawn in Noteworthy, the handwriting font of the system,
instead of the bundled one. Where the system doesn't have the font, the
bundled font stays. Areas stay plain where hatching would harm reading, such as
under light text. The lines come from rough.js in Swift-DiagramKit.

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
Every ID is unique: where G writes one ID on several elements, the repeats
get IDs of their own and references keep pointing to the first.
