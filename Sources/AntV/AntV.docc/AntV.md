# ``AntV``

Render AntV G2 charts in SwiftUI or export them as SVG, vector PDF and PNG.

## Overview

Swift-AntV bundles [G2](https://g2.antv.antgroup.com), AntV's grammar of
graphics, with its G rendering engine, and runs them on the device without a
network or WebKit. A chart is a G2 specification in JSON, the object you would
pass to G2's `chart.options`. JavaScriptCore turns it into SVG, from any
thread, and [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit)
draws that SVG to vector PDF. Display a chart with ``G2View`` or use
``G2Renderer`` to obtain ``Artwork`` for export.

```swift
import AntV

G2View(#"""
{"type": "interval", "data": [{"genre": "Sports", "sold": 275}, {"genre": "Action", "sold": 120}],
 "encode": {"x": "genre", "y": "sold", "color": "genre"}}
"""#)
```

The package supports macOS 14 and iOS 17 or later, and requires Swift 6.4
tools. It isn't affiliated with Ant Group or the AntV project.

## Topics

### Guides

- <doc:GettingStarted>
- <doc:RenderingAndExport>
- <doc:ErrorsAndCaching>
- <doc:SecurityAndLimits>

### Display and rendering

- ``G2View``
- ``SwiftUICore/View/g2Renderer(_:)``
- ``G2Renderer``
- ``G2Engine``
- ``G2SVG``
- ``G2Options``
- ``G2Theme``
- ``Artwork``

### Persisting artwork

- ``ArtworkKey``
- ``ArtworkStore``
- ``MemoryArtworkStore``

### Errors and diagnostics

- ``AntVError``
- ``AntVDiagnostic``
