# Getting started

Add the package, show a chart, and export it.

## Add the package

In `Package.swift`:

```
.package(url: "https://github.com/ThorFuchs/Swift-AntV.git", from: "0.3.0"),
```

Then add the product `AntV` to your target. Swift Package Manager also
resolves Swift-JSON and Swift-VectorKit, and downloads VectorKit's prebuilt
bridge.

## Show and export a chart

``G2View`` renders asynchronously and follows the color scheme with G2's
light and dark themes. ``G2Renderer`` returns ``Artwork`` with SVG, a vector
PDF and PNG export.

```swift
import AntV
import SwiftUI

struct SalesView: View {
    let chart = #"""
        {"type": "interval", "title": "Games sold",
         "data": [{"genre": "Sports", "sold": 275}, {"genre": "Strategy", "sold": 115}],
         "encode": {"x": "genre", "y": "sold", "color": "genre"}}
        """#

    var body: some View {
        G2View(chart)
            .task { await G2Renderer.shared.prewarm() }
    }

    func export() async throws -> (svg: String, pdf: Data, png: Data) {
        let artwork = try await G2Renderer.shared.render(chart, options: G2Options(width: 480, height: 320))
        return (artwork.svg, artwork.pdf, try artwork.png(scale: 2))
    }
}
```

Call ``G2Renderer/prewarm()`` early: loading G2 takes a few hundred
milliseconds, while a warm render takes tens of milliseconds.
