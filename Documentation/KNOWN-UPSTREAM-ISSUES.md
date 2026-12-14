# Known upstream issues

Bugs and limitations in the bundled third-party code that Swift-AntV works
around or that chart authors run into. The bundle is never patched; where the
package can compensate without changing third-party code it does so in
`Sources/AntV/Resources/prelude.js` or `host.js`, and the workaround is named
below. Versions are those pinned in `Scripts/upstream/package-lock.json`:
G2 5.4.8, @antv/component 2.1.12, G 6.3.3 (g-lite 2.7.2, g-svg 2.1.3),
@antv/expr 1.0.2.

Reproductions are G2 specifications, as passed to `chart.options` (and to
`G2Renderer`). They were checked with the bundled engine on 13 December 2026.

## G2 5.4.8

### Errors after `chart.render()` resolves are lost

G2 starts some drawing work without awaiting it (a mark's components and
labels). An error there rejects a promise nobody handles, `render()` still
resolves, and the chart is drawn without the mark.

```json
{"type": "link", "data": [{"x": 1, "y": 1, "x1": 2, "y1": 2}],
 "encode": {"x": ["x", "x1"], "y": ["y", "y1"]}, "style": {"shape": "arrow"}}
```

Expected: `render()` rejects with `Unknown Component: shape.link.arrow`.
Actual: it resolves; the error is an unhandled rejection.

Workaround: the engine tracks unhandled rejections and exceptions in timers
and fails the render with `AntVError.parse("G2 failed while drawing the chart: …")`.

### Composite children and facet axes keep the light theme

`theme` on the root of a `spaceFlex`, `spaceLayer`, `repeatMatrix` or
`facetRect` doesn't reach its children: their axes, titles and legends stay
near-black on a dark background.

```json
{"type": "spaceFlex", "theme": {"type": "dark"}, "children": [
  {"type": "interval", "data": [{"a": "A", "b": 3}], "encode": {"x": "a", "y": "b"}}]}
```

Workaround: the engine copies the root theme into every child that doesn't
set its own `theme.type`.

### Text marks and continuous legend titles are near-black in every theme

The theme sets `text.text.fill` to `#1D2129` for all themes, and
`legendContinuous` has no `titleFill`, so in `dark` and `classicDark` both are
unreadable.

```json
{"type": "text", "theme": {"type": "dark"}, "data": [{"a": "A", "b": 3, "t": "hello"}],
 "encode": {"x": "a", "y": "b", "text": "t"}}
```

Workaround: in the dark themes the engine adds `text.text.fill` and
`legendContinuous.titleFill` (`#fff`) to the theme unless the chart sets them.

### The same ID on every label background

The advanced text shape appends its background with `maybeAppend('background', 'rect')`,
which writes `id="background"` on the background of every label
(`shape/text/advance.js`), so the SVG has duplicate IDs.

Workaround: `host.js` gives repeated IDs new ones; references keep pointing
to the first element.

### Expression strings aren't accepted in axis options

`encode`, `style` and `labels` accept `"{…}"` expressions, but axis
`labelFormatter` and `tickFilter` don't:

```json
{"type": "interval", "data": [{"a": "A", "b": 3}], "encode": {"x": "a", "y": "b"},
 "axis": {"y": {"labelFormatter": "{a + ' kg'}", "tickFilter": "{i % 2 === 0}"}}}
```

Actual: `invalid format: {a + ' kg'}`, `string "{i % 2 === 0}" is not a function`.
No workaround: format values in the data, or use the axis' built-in formats.

### The tree mark ignores its own coordinate and crashes in polar

`coordinate` on a `tree` mark has no effect (the drawing is identical without
it), and a `tree` in a view with a polar coordinate fails with
`undefined is not iterable`.

```json
{"type": "tree", "coordinate": {"transform": [{"type": "transpose"}]},
 "data": {"value": {"name": "root", "children": [{"name": "a"}, {"name": "b"}]}}}
```

Workaround for authors: put the coordinate on an enclosing `view`. Radial
trees aren't possible.

### Link and vector marks have no default stroke

Without a `color` encoding or `style.stroke`, `link` and `vector` draw paths
with no stroke, so nothing is visible.

```json
{"type": "link", "data": [{"x": 1, "y": 1, "x1": 2, "y1": 2}],
 "encode": {"x": ["x", "x1"], "y": ["y", "y1"]}}
```

Workaround for authors: set `style.stroke` or encode `color`.

### Partition needs a value on every parent

Without `value` on inner nodes the parents aren't drawn and the children
overlap at the left edge.

```json
{"type": "partition", "encode": {"value": "value", "name": "name"},
 "data": [{"name": "root", "children": [
   {"name": "a", "children": [{"name": "a1", "value": 2}, {"name": "a2", "value": 3}]},
   {"name": "b", "value": 4}]}]}
```

Workaround for authors: give every parent the sum of its children.

### The kde transform's `width` must be an integer

```json
{"type": "density", "encode": {"x": "g", "y": "y", "size": "size", "color": "g"},
 "data": {"type": "inline", "value": [{"g": "a", "v": 1}, {"g": "a", "v": 2}, {"g": "b", "v": 3}],
          "transform": [{"type": "kde", "field": "v", "groupBy": ["g"], "size": 20, "width": 2.5}]}}
```

Actual: `Cannot read properties of undefined (reading 'y')`. `"width": 3` works.

### Force graph: no padding and no legend

`forceGraph` places nodes up to the edge of the plot, so nodes and their
labels are cut off unless the chart sets `inset…`, and a `nodeColor`
encoding never gets a legend (the `legend` option has no effect).

```json
{"type": "forceGraph", "encode": {"nodeColor": "g"}, "legend": {"color": {"title": "Group"}},
 "nodeLabels": [{"text": "id"}],
 "data": {"value": {"nodes": [{"id": "Ana", "g": "x"}, {"id": "Ben", "g": "y"}, {"id": "Cleo", "g": "x"}],
                    "links": [{"source": "Ana", "target": "Ben"}, {"source": "Ben", "target": "Cleo"}]}}}
```

Workaround for authors: set `insetTop`, `insetRight`, `insetBottom` and
`insetLeft`, and explain colours in a title or a text mark.

### Connector: label position `top` and marker styles

A connector label with `"position": "top"` fails with
`t.replace is not a function` when both `y` channels use the same field, and
`endMarkerSize` and `endMarkerFill` in the connector's `style` are ignored.

```json
{"type": "view", "data": [{"x": "A", "y": 10}, {"x": "B", "y": 20}], "children": [
  {"type": "interval", "encode": {"x": "x", "y": "y"}},
  {"type": "connector", "data": [{"x1": "A", "x2": "B", "top": 20, "c": "+100%"}],
   "encode": {"x": ["x1", "x2"], "y": ["top", "top"]},
   "labels": [{"text": "c", "position": "top"}]}]}
```

Workaround for authors: keep the default label position and move the label
with `textBaseline: "bottom"` and `dy`.

## @antv/component 2.1.12

### Marker symbols need a global `Image`

The marker's type check runs `symbol instanceof Image` whenever the symbol is
an object (`ui/marker/utils.js`). Outside a browser this throws
`ReferenceError: Image is not defined`, which (through the lost errors above)
silently drops the `connector` mark and `shape: "badge"` text.

Workaround: the engine defines an `Image` class that can't be created, so the
check works and nothing can load.

## @antv/expr 1.0.2

G2 evaluates `"{…}"` strings with @antv/expr. Some of its behaviour differs
from JavaScript:

- Unary minus binds tighter than member access: `{-a.b}` fails with
  `Cannot apply unary - to non-number: [object Object]`. Write `{0 - a.b}`.
- Method calls return the function instead of calling it:
  `{a.b.toFixed(1)}` renders `function toFixed() { [native code] }`. Format
  values in the data.
- No built-ins: `Math`, `String` and `Number` are undefined
  (`Undefined variable: Math`). Compute values in the data.
