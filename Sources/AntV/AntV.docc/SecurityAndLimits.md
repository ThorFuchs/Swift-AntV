# Security and limits

What a chart can and can't do, and the bounds on its work.

## Data, not code

A chart is strict JSON, so it can't contain JavaScript functions. G2's string
expressions (`"{a.value * 2}"`) are interpreted by G2's own parser, which
can only call its registered functions; nothing is compiled.

Before the engine runs, these are rejected with their position:

- External data: `data: {"type": "fetch"}` and custom connectors.
- Images and HTML: the `image`, `html` and `shape` marks, and the keys
  `src`, `imageMask`, `url`, `href`, `innerHTML` and `render`.
- Any string that refers to an external resource (`http:`, `https:`,
  `file:`, `data:` with a media type, `url(…)`).
- Marks that need a real canvas: `heatmap` (use `cell`) and `wordCloud`.

The engine has no `fetch`, `XMLHttpRequest` or `WebSocket`. `Image` exists
only as a name for G's `instanceof` checks on marker symbols: it can't be
created, so it never holds a source or loads anything. The engine's
SVG is checked to contain only drawing elements, without event handlers or
references outside itself.

The SVG isn't a sanitization boundary for HTML. Apply your own policy before
embedding it in a web page.

## Limits

- Sources longer than ``G2Renderer/maximumSourceLength`` characters, or
  nested more than 128 levels, are rejected.
- Charts are at most ``G2Options/maximumDimension`` points wide and high.
- JavaScriptCore has no execution deadline; the source limits bound a render.

## Not supported

Interactions, tooltips and animations don't apply to static output. Label
formatters and other options that need a JavaScript function can't be
expressed; use G2's string expressions instead.
