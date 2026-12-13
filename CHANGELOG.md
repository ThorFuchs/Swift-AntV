# Changelog

## Unreleased (0.1.0)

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
