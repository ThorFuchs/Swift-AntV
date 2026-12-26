# Changelog

## 0.3.0 (2026-12-26)

- `G2Options.look = .notebook` draws charts as in a notebook: wavering lines
  and hatched areas on the same layout, with text in the system's handwriting
  font, Noteworthy instead of Liberation Sans. The lines come from
  rough.js in Swift-DiagramKit (`WebNotebook`). The default, `.normal`, draws
  as before, with the same SVG, IDs and cache keys.

## 0.2.1 (2026-12-23)

- The example catalogue grows from 90 to 142 specifications: funnels and
  candlesticks are new types, and after its three tiers a type can list
  variations, entries without a `tier` key. 46 of them cover further forms of
  the G2 gallery, all original.
- Requires Swift-JSON 2 (`from: "2.0.0"`, before 1.11 or later). The API of this package
  and its drawings do not change. An app that also uses Swift-JSON directly
  moves to 2.x with this update.

## 0.2.0 (2026-12-19)

- The runtime, the DOM and the offscreen canvas come from `runtime.js`,
  `dom.js` and `canvas.js` in
  [Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit) 0.3.0
  (`DiagramKitWeb`), shared with the other JavaScriptCore engines, instead of
  this package's own copies in `prelude.js`: the fixed clock, seeded
  randomness, timers and animation frames, late-error tracking, the blocked
  network, and G's canvas ink metrics. The prelude only installs them.
- The SVG keeps its drawing: the only change is that CSS translations turned
  into `transform` attributes now come after an element's other attributes.
  `ArtworkKey.currentRevision` is 2, so stored artwork is drawn again.
- The Node engine test loads those scripts from the Swift-DiagramKit
  checkout, or from the folder `DIAGRAMKIT_WEB` names.

## 0.1.1 (2026-12-14)

- Errors G2 raises after its render promise resolves (a rejected promise
  nobody handles, an exception in a timer or animation frame) fail the render
  with `AntVError.parse` instead of returning a chart with a mark missing. The
  SVG is taken after a short settling time on the virtual clock.
- `Image` exists in the engine as a class that can't be created, so G's
  `instanceof Image` checks on marker symbols work: the `connector` mark and
  `shape: 'badge'` text render. Nothing can load an image.
- The chart's theme reaches the children of `spaceFlex`, `spaceLayer`,
  `repeatMatrix` and facets (a child's own theme wins), and the dark themes
  give text marks and continuous-legend titles light text unless the chart
  sets a colour.
- IDs in the SVG are unique: repeats of an ID that G writes on several
  elements are renumbered, and references point to the first.
- [Documentation/KNOWN-UPSTREAM-ISSUES.md](Documentation/KNOWN-UPSTREAM-ISSUES.md)
  lists G2 and @antv/expr bugs with reproductions and workarounds.
- An example catalogue in `Examples/Catalog`: 90 original charts, one simple,
  advanced and showcase example for each of 30 mark and chart families, with a
  `catalog.json` manifest that Swift-Diagram-Gallery copies. The Swift tests
  and the Node engine test render every example in the light and dark themes.

## 0.1.0 (2026-12-14)

- `G2Renderer`, `G2View` and `G2Engine` render AntV G2 charts from JSON
  specifications to SVG, vector PDF and PNG, offline and without WebKit: G2
  5.4.8 with G 6.3.3 and its SVG renderer run in JavaScriptCore, and
  Swift-VectorKit draws the PDF.
- Text is measured and drawn with the bundled Liberation Sans, so layout and
  output agree on every device.
- External data, images, HTML, canvas-only marks and external references are
  rejected with their position; the SVG is checked to contain only drawing
  elements.
- Output is deterministic: fixed clock, seeded randomness, renumbered IDs.
- Wrapped labels (`labelWordWrap`) keep their lines: the `<tspan>`s that G's
  SVG renderer writes as HTML with unquoted attributes are quoted, so the SVG
  stays well-formed XML for VectorKit.
- Themes (`light`, `dark`, `classic`, `classicDark`, `academy`), size options,
  caching, an `ArtworkStore`, batches and a SwiftUI view follow the engine
  package contract.
