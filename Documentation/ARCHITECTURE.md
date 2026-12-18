# Swift-AntV architecture

Status: being implemented, 13 December 2026. The owner confirmed the scope and
design below (decisions A1 to A4).

## Scope (A1, A2)

AntV is a family of libraries. Swift-AntV starts with **G2** (charts, about
500,000 npm downloads a week) and is one package with one module, `AntV`, so
later engines share its runtime, bundle and fonts:

| Library | Plan | Reason |
| --- | --- | --- |
| G2 5.4.8 | 0.1 | Most used; JSON specifications; proven in the spikes below |
| G6 5.1.1 | 0.2 | Graph visualization on the same G renderer; JavaScriptCore support still to be spiked |
| Infographic, GPT-Vis | later | 0.x or fast-moving; Infographic loads icons and fonts from the network |
| S2, X6, L7, F2, AVA, G2Plot | no | Interactive, WebGL, superseded, or not renderers |

## Runtime (A3)

```
G2 specification (JSON)
  └─ Swift: G2Spec — strict JSON, rejected keys, types and external strings, with positions
  └─ JSContext (any thread, behind a lock)
       ├─ dom.js (Swift-DiagramKit, DiagramKitWeb): the shared DOM and canvas, text measured
       │              with the bundled fonts through CoreText
       ├─ prelude.js: dom.js installed as the global document, G's canvas ink metrics, timers and
       │              animation frames run by the host, fixed clock, seeded Math.random,
       │              no fetch/XMLHttpRequest/WebSocket, an Image that can't be created
       │              (for instanceof checks), unhandled rejections and timer errors collected
       ├─ antv/antv.js: esbuild bundle of @antv/g2, @antv/g, @antv/g-svg (html2canvas stubbed)
       └─ host.js: Chart on a G Canvas with the SVG renderer, animations off, theme
                   passed to composite children and dark text defaults, a settling
                   time after render() that fails on late errors, serialization,
                   CSS-to-SVG transforms, ID renumbering with unique IDs
  └─ Swift: SVGInspection — drawing elements only, internal references only; fonts normalized
  └─ Swift-VectorKit: PDF and PNG with the same bundled font
```

No WebKit is used. WebKit remains the fallback if a later engine needs a real
browser.

## Font (A4)

Liberation Sans 2.1.5 (OFL-1.1), the same files that Swift-PlantUML uses. G
measures text through its offscreen canvas: `measureText` comes from CoreText,
and the pixel scan G uses for a font's ascent and descent gets a synthetic
image built from CoreText's ink bounds. Every `font-family` in the SVG becomes
`Liberation Sans`, which VectorKit draws.

## Spike results (13 December 2026)

Run in Node 22 (`vm`, code generation from strings and WebAssembly off), in
Bun 1.4.4 (JavaScriptCore) and, for reference, in Chromium with the same bundle.

- **Bundle.** `npm ci` from the lockfile and esbuild 0.28.2 produce a
  byte-identical 1.2 MB script on every run. No `eval`, no `XMLHttpRequest`
  (html2canvas is stubbed), one `new Function` in d3-dsv's CSV parser, which
  is reachable only through the rejected fetch connector.
- **Coverage.** 18 chart types render: bar, stacked, grouped, line with
  points, stacked area, scatter with size, pie with labels, donut, radar,
  rose, histogram, box plot, cells with a continuous legend, treemap, sankey,
  funnel, string expressions and jitter.
- **Fidelity.** Every one has the same element structure as G2 in Chromium;
  only text metrics differ (the spike measured with a stand-in, the package
  uses CoreText).
- **Determinism.** Byte-identical across runs and render orders once IDs are
  renumbered per render: G numbers elements with process-wide counters.
  Node (V8) and JavaScriptCore differ only in the last digit of a few
  trigonometric results, as expected across JavaScript engines.
- **Not possible without a real canvas.** Word clouds (d3-cloud places words
  by reading rendered glyph pixels) and heatmap marks (canvas `toDataURL`).
  Both are rejected.
- **Shim surface.** Elements, fragments, raw `innerHTML` (G's SVG renderer
  writes escaped text and gradient stops this way), `querySelector` for `#id`
  and `[name=value]`, a 2D context, `addEventListener` no-ops, `setInterval`.

## Security

See `Sources/AntV/AntV.docc/SecurityAndLimits.md`. In short: JSON only, G2's
expression interpreter instead of code, rejected loaders and canvas-only
marks, no network APIs in the context, a checked SVG.
