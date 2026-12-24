# Capture document format, version 1 (draft)

This specification, schema and fixtures are available under the [MIT license](../LICENSE). Anyone can author or implement the format independently of Capture. The format describes editable marks on an image. App menus, Finder registration, CLI and MCP support are separate work.

## Make a document

1. Create a directory named `demo.capture`. Copy [source.png](examples/arrow.capture/source.png) into it.
2. Save the following UTF-8 text as `document.json` in that directory.

```json
{
  "version": 1,
  "annotations": [{
    "id": "00000000-0000-4000-8000-000000000001",
    "type": "arrow",
    "start": {"x": -12, "y": 12.5},
    "end": {"x": 130, "y": 48},
    "color": "#DF254FFF",
    "strokeWidth": 4
  }]
}
```

3. Change the arrow tip by editing only `end`. Commit both files initially and review the JSON diff for later edits.

The [steps example](examples/steps.capture) places two numbered badges beside the dot. The [arrow example](examples/arrow.capture) points from outside the left edge to the blue dot on a 176 × 96 image. The [styles example](examples/styles.capture) shows a yellow highlight inside a blue rectangle, a red ellipse around the dot and a white label on a dark background. An empty annotations array is valid.

## Package rules

Use exactly two ordinary files with the names above. No links, extra entries, external references, previews or history. Copy the whole directory. Use exclusive creation or a safe replacement policy. Never overwrite a file that failed to load.

- `source.png` is the current lossless base image, at most 128 MiB. Use upright, non-interlaced 8-bit sRGB RGB or RGBA pixels with straight alpha. Width and height are each 1–16,384 pixels and their product must not exceed 32,000,000. Version 1 uses a minimal PNG profile with only IHDR, one or more consecutive IDAT chunks and IEND, valid checksums and no trailing data. Convert to sRGB and strip metadata when authoring. This removes ambiguity about orientation, profiles and hidden metadata.
- `document.json` is at most 8 MiB. Use UTF-8 without a BOM, unique object keys and finite numbers interpreted as binary64. Object order and whitespace carry no meaning. Use the [Draft 2020-12 schema](v1.schema.json) for the complete required fields and ranges. All objects are closed. Omit optional editor state entirely.
- The source contains any committed pixel edits. A blur changes the base pixels. A flattened crop becomes a new source with its own origin and no baked-in marks repeated in the array. Editable overlays can be removed. Neither blur nor an opaque overlay guarantees redaction. Share only source pixels you intend to disclose.

## Drawing semantics

Use source pixels throughout. The top-left edge is (0, 0), x increases right and y increases down. Bounds start at their top-left corner. Retain fractions and negative positions. Include off-image content in the canvas and round outer edges outward only when rasterizing. Check final render dimensions before allocation, since valid marks can extend beyond the source.

Draw up to 4,096 annotations in array order, back to front. Preserve each UUID across edits. UUID comparison ignores case. Colors are sRGB `#RRGGBBAA` with straight alpha, composited source-over.

| Type | Geometry and appearance |
| --- | --- |
| step | Circular badge with a centered integer (1–999), center point and diameter (12–512 pixels). Use contrasting digits and a white rim. |
| arrow | Distinct start and end points. The filled arrowhead points to end. Stroke width controls shaft and head scale. |
| rectangle, ellipse | Unfilled outline centered on the boundary of the given box. |
| highlight | A dot for one point, otherwise a continuous round stroke through the ordered points at 35% of the supplied alpha. |
| text | Center and wrap plain text within bounds on the background color. Use transparent black for no background. Use bold system sans at the requested pixel size with local glyph fallback. |

Do not download fonts. A font name field is invalid in v1. Preserve Unicode text, including newlines. Geometry, order, content and styles must survive a round trip. Exact glyphs, antialiasing and arrow contours can vary across renderers. Compare pixels only with matching renderer, fonts and environment.

## Compatibility and validation

Read the version before interpreting marks. Future Capture readers must retain v1 support. A change to the accepted fields or semantics requires a new integer version. Fail the entire read on an unsupported version, type or field. Never silently discard data or rewrite the input. See [invalid manifests](invalid).

Validate the schema, then check package structure, byte limits, PNG profile and decoding, unique IDs and distinct arrow endpoints separately. Bound reads and decompression before allocating. A schema alone cannot validate files or relationships between values.

From the repository root, run the independent fixture checks with Python, jsonschema and Pillow, for example with `uv run --with jsonschema --with pillow python Format/check_examples.py`. These check the schema, sample geometry and image content. The Swift tests also exercise malformed packages and compatibility.

## Swift reference API

`CaptureDocument(json:)` and `json()` read and write a manifest independently of the asset. `CapturePackage` validates the package and exposes the original PNG bytes and pixel dimensions. For example, in a throwing function with file URLs for a source package and a new destination:

```swift
import CaptureCore

var package = try CapturePackage(reading: source)
package.document.annotations.append(.init(
    color: "#DF254FFF",
    shape: .arrow(start: .init(x: 20, y: 12), end: .init(x: 138, y: 48), strokeWidth: 4)
))
try package.write(to: destination)
```

The writer stages both files beside the destination and fails if it already exists. Readers reject linked package entries, including hard links. A changed annotation preserves the PNG bytes. Swift may normalize JSON layout, UUID casing and number spelling on first write.
