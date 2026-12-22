# Swift-AntV

[![Version](https://img.shields.io/github/v/tag/ThorFuchs/Swift-AntV?sort=semver&filter=%21bridge-%2A&label=version)](https://github.com/ThorFuchs/Swift-AntV/tags)
[![CI](https://github.com/ThorFuchs/Swift-AntV/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-AntV/actions/workflows/ci.yml)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%20%7C%20iOS%2018-lightgrey.svg)](#requirements)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

[AntV G2](https://g2.antv.antgroup.com) charts for SwiftUI and document
export on macOS and iOS: rendered on the device into deterministic SVG, vector
PDF and PNG, without WebKit or a network.

- **The real G2.** G2 5.4.8 with AntV's G engine and its SVG renderer runs in
  JavaScriptCore: bars, lines, areas, points, pies, radar, rose, box plots,
  cells, treemaps, sankeys, funnels and G2's transforms and coordinates.
- **JSON in, nothing else.** A chart is the object you would pass to G2's
  `chart.options`. G2's string expressions work; JavaScript functions can't
  be expressed, and external data, images and HTML are rejected.
- **Vector PDF without WebKit.** [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit)
  draws the SVG with the bundled font that measured the text.
- **Deterministic.** Fixed clock, seeded randomness, renumbered IDs.

```swift
import AntV

G2View(#"""
{"type": "interval", "data": [{"genre": "Sports", "sold": 275}, {"genre": "Action", "sold": 120}],
 "encode": {"x": "genre", "y": "sold", "color": "genre"}}
"""#)

let chart = #"{"type": "line", "data": [{"x": 1, "y": 3}, {"x": 2, "y": 5}], "encode": {"x": "x", "y": "y"}}"#
let artwork = try await G2Renderer.shared.render(chart, options: G2Options(width: 480, height: 320, theme: .dark))
let pdf = artwork.pdf               // vector PDF
let png = try artwork.png(scale: 2) // PNG at 2x
let svg = try G2Engine.shared.svg(chart).svg // any thread
```

## Installation

```swift
.package(url: "https://github.com/ThorFuchs/Swift-AntV.git", from: "0.2.0"),
```

Add the product `AntV` to your target.

## Performance

Release build on the GitHub Actions `xcode-27` macOS runner (Xcode 27.2), measured
by `SWIFT_ANTV_BENCHMARK=1 swift test -c release --filter RenderBenchmark`
(CI run of 2026-12-15 on `866c228`; absolute times vary with hardware and load):

| Step | Time |
| --- | --- |
| First SVG (JavaScriptCore context, G2 evaluation, bar chart) | 267 ms |
| `prewarm()` | 89 ms |
| Warm SVG of 19 chart types | 1,746 ms in total (30–196 ms each) |
| PDF of a grouped bar chart (Swift-VectorKit) | 4.8 ms |
| Warm batch of 19 charts, SVG and PDF | 2,025 ms |
| Cache hits for 19 charts | 10 ms |

## Requirements

- Swift 6.4 tools and Xcode 27.2 or newer.
- macOS 15 or iOS 18 (Swift-JSON's minimum). visionOS isn't supported yet: Swift-VectorKit's Rust
  bridge has no visionOS build.

## Examples

[Examples/Catalog](Examples/Catalog) holds 142 original chart specifications:
a simple, an advanced and a showcase example for each of 32 mark and chart
families, from bars, lines and pies to violins, connectors, vector fields, sankeys, chords,
force graphs, funnels, candlesticks, gauges, facets and dashboards, and 46 variations such as
waterfall, marimekko, bump and pareto charts. They show G2's themes, the
expression syntax and how to keep a chart readable in the dark theme, and the
tests render all of them.

## How it works

G2 and G expect a browser. A small bundled script gives them the parts they
use: SVG elements, a serializer, an offscreen canvas whose text measurement
comes from CoreText with the bundled Liberation Sans, and timers and animation
frames that the engine runs itself. The bundle is built reproducibly from a
pinned npm lockfile; see [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md).

Not supported: interactions and tooltips (the output is static), word clouds
and heatmap marks (they need a real canvas), images and HTML marks, fetched
data, and options that need a JavaScript function. G6, Infographic and GPT-Vis
are candidates for later versions.

Bugs in the bundled G2, its components and its expression language, with
reproductions and the package's workarounds, are listed in
[Documentation/KNOWN-UPSTREAM-ISSUES.md](Documentation/KNOWN-UPSTREAM-ISSUES.md).

## Security and limits

Charts are strict JSON, so they can't contain JavaScript functions; G2's string
expressions are interpreted by its own parser. Fetched data, image and HTML
marks, and strings that refer to an external resource are rejected with their
position, and the engine has no `fetch`, `XMLHttpRequest` or `WebSocket`. The
SVG is checked to contain only drawing elements.

See the [security guide](Sources/AntV/AntV.docc/SecurityAndLimits.md) for the
details and their limits, and report vulnerabilities privately as described in
[SECURITY.md](SECURITY.md).

## Documentation

The DocC reference and guides are published on the [Swift Package
Index](https://swiftpackageindex.com/ThorFuchs/Swift-AntV). Run
`Scripts/build-docc.sh` to validate and build them locally.

## Related projects

Swift-AntV is one engine of the Swift diagram family.
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) puts it and the
other engines behind one API, and
[Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery)
shows them side by side.

| Package | What it is |
| --- | --- |
| [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) | One API for every engine below: a registry that finds the engine by fence or file extension, shared request, artwork and error types, and the adapters. Apps that show more than one kind of diagram depend on this. |
| [Swift-Mermaid](https://github.com/ThorFuchs/Swift-Mermaid) | Mermaid diagrams (flowcharts, sequence, class, state, Gantt and more), drawn by bundled Mermaid in offscreen WebKit. |
| [Swift-PlantUML](https://github.com/ThorFuchs/Swift-PlantUML) | PlantUML diagrams, drawn by PlantUML's JavaScript build in JavaScriptCore with Graphviz from Swift-GraphViz. |
| [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz) | DOT graphs with all eight Graphviz layout engines, from a Rust port of Graphviz linked into the app. |
| [Swift-Vega-Lite](https://github.com/ThorFuchs/Swift-Vega-Lite) | Vega-Lite charts from JSON, drawn in JavaScriptCore. |
| [Swift-ECharts](https://github.com/ThorFuchs/Swift-ECharts) | Apache ECharts charts from JSON, drawn in JavaScriptCore. |
| [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit) | SVG to vector PDF and PNG without WebKit; the shared rendering core of the engines. |
| [Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery) | A macOS demo app with every engine's examples side by side and a playground. |

## Contributing and support

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, ask
questions and report bugs as described in [SUPPORT.md](SUPPORT.md), and report
vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Everyone
taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Swift-AntV is licensed under [Apache-2.0](LICENSE). It bundles G2, G and their
dependencies (MIT, ISC, BSD-3-Clause, 0BSD) and Liberation Sans (OFL-1.1); see
[NOTICE](NOTICE) and [Licenses/THIRD-PARTY.md](Licenses/THIRD-PARTY.md). It
isn't affiliated with Ant Group or the AntV project.
