# Example catalogue

The official examples of Swift-AntV: 142 original G2 chart specifications, one
**simple**, one **advanced** and one **showcase** example for each of the 32
mark and chart families that the package renders, plus 46 variations. They are the starting point
for people new to G2 and a test bed for the package: the Swift tests and the
Node engine test render every one of them.

The gallery app of
[Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine)
(`Apps/DiagramGallery`) copies this folder, so a change
here reaches the gallery app with its next build.

## Tiers and variations

| Tier | What it shows |
| --- | --- |
| `simple` | The smallest chart that shows what the type is for, in G2's default theme, with 3 to 10 elements. Copy it as a starting point. |
| `advanced` | A realistic, medium-sized chart that uses the type's important options: grouping, labels, scales, several series, layout settings. |
| `showcase` | A polished chart with the shared palette, a G2 theme (`classic`, `classicDark`, `academy`), gradients, rounded corners and annotations. |

After the tiers a type can list any number of **variations**: further forms of
the type that the upstream gallery is known for, such as a waterfall under `bar`
or a bump chart under `line`. A variation has
no `tier` key, its file is named `variation-<slug>.json`, and its title names the form first.
The upstream gallery only served as a list of forms; specifications and data are
our own.

G2's `heatmap` mark is missing on purpose: it paints pixels on a canvas, and
the package's offscreen canvas only measures text, so the mark comes out
empty. A fine `cell` grid shows the same data.

Showcase and advanced examples draw from one palette so the catalogue reads as
one product: indigo `#4F46E5`, teal `#0D9488`, coral `#F97362`, amber
`#F59E0B`, violet `#8B5CF6`, sky `#0EA5E9` and rose `#E11D48`, with slate
`#64748B` for text that must read on light and dark backgrounds.

## Layout and manifest

Each type has a folder named after its `id`, with files named
`<tier>-<slug>.json` or `variation-<slug>.json`. Every file is a complete G2 specification, the object
you would pass to G2's `chart.options`, pretty-printed with two spaces.

`catalog.json` lists the types from the most common to the most exotic:

```json
{
  "schemaVersion": 1,
  "engine": "antv",
  "tiers": ["simple", "advanced", "showcase"],
  "types": [
    {
      "id": "bar",
      "title": "Bar and column",
      "symbol": "chart.bar.fill",
      "summary": "Interval marks that compare one value across categories.",
      "examples": [
        {
          "file": "bar/simple-library-loans.json",
          "tier": "simple",
          "title": "Library loans by genre",
          "summary": "Five columns from one interval mark in the default theme.",
          "features": ["interval mark", "x and y encoding"],
          "darkSafe": true
        }
      ]
    }
  ]
}
```

- `symbol` is an SF Symbols 6 name for the type.
- `features` names the options an example demonstrates (two to six), so a
  reader can find "how do I do X".
- `darkSafe` is `true` when the example reads well with `G2Options(theme: .dark)`.
  The package passes the theme to the children of composite nodes and gives
  text marks a light default in the dark themes, so G2's default text colours
  follow the theme; a colour an example sets itself stays as it is in both
  themes, so pick one that reads on both backgrounds (the slate `#64748B` for
  secondary text, for example). Every example is dark-safe.
- `size` is the `[width, height]` in points that the example is designed for;
  without it the example is designed for 760 × 480. Pass it as
  `G2Options(width:height:)`.

## Adding an example

1. Write the specification in the type's folder as `variation-<slug>.json`, with
   invented data and no URLs, images or HTML (the package rejects them; see
   `SecurityAndLimits.md`). Use expressions such as `"{a.value * 2}"` where G2
   would take a function.
2. Add it to `catalog.json` after the tiers. Each type keeps exactly one example
   per tier, so a new tiered example replaces one or comes with a new type.
3. Render it: `node Tests/Engine/engine-test.mjs /tmp/svg` writes every
   example, light and dark, to `/tmp/svg/catalog/`, and `swift test --filter Catalog`
   renders it with `G2Renderer` and VectorKit on macOS. Look at both themes.
