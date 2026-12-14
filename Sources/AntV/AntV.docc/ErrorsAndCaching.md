# Errors and caching

Understand failures, positions and the caches.

## Errors

Renders throw ``AntVError``:

- ``AntVError/parse(_:)``: the chart isn't a JSON object, refers to an
  external resource, uses a mark or data source that can't render offline,
  or G2 couldn't build or draw it. G2 draws some parts of a chart after its
  render has finished; an error there (an unknown shape, an expression G2
  can't evaluate) fails the render too, with a message that starts
  `G2 failed while drawing the chart:`, instead of returning a chart with a
  mark missing.
- ``AntVError/tooLong``: the source exceeds ``G2Renderer/maximumSourceLength``.
- ``AntVError/invalidOptions(_:)``: an invalid size, ID prefix or PNG scale.
- ``AntVError/engine(_:)``: JavaScriptCore or VectorKit failed.

JSON errors and rejected values carry their position in
``AntVDiagnostic/line`` and ``AntVDiagnostic/column``.

```swift
import AntV

func explain(_ chart: String) -> String {
    do {
        _ = try G2Engine.shared.svg(chart)
        return "OK"
    } catch AntVError.parse(let diagnostic) {
        return diagnostic.description
    } catch {
        return "Rendering failed: \(error)"
    }
}
```

## Caching

Each ``G2Renderer`` keeps a bounded in-memory cache of artwork and parse
errors, keyed by the exact source bytes and options; read it with
``G2Renderer/cached(_:options:)``. Engine failures and invalid options aren't
cached. Before rendering, the renderer asks its ``ArtworkStore`` with the
``ArtworkKey`` and saves new artwork there. Implement the protocol to keep
artwork on disk, using ``ArtworkKey/digest`` as the file name.
``G2Renderer/reset()`` empties the in-memory cache but not the store.
