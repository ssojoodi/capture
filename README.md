# Capture

Capture is a minimal native macOS screenshot annotation app.

See the [open .capture document format](Format/README.md) for the v1 specification, schema and examples.

The goal is a fast, light-mode editor for common screenshot markup:

- arrows
- numbered steps (press N or Option-N and click repeatedly, then Esc to select and move)
- text
- blur and permanent redaction
- crop
- rectangles and ellipses
- copy flattened image to clipboard
- export as PNG (or JPEG with an image-matched background)

Select an arrow, shape, or text box and press Command-C (or choose Edit > Copy Annotation) to copy that object as a transparent PNG for Keynote or other apps. Text editing keeps normal text-selection copying. The pasted object is an image, not an editable native shape.

Copy Image (Shift-Command-C) writes the full canvas as PNG to the clipboard. Export and Save As default to PNG; use a `.jpg` or `.jpeg` filename for JPEG. PNG preserves transparency, including empty space around annotations outside the original image. JPEG fills transparent areas with the average visible image color (white if the image is fully transparent). Save keeps the format of an existing PNG or JPEG file.

## Requirements

- Apple Silicon Mac running macOS 14.0 or newer
- Full Xcode app, not only Command Line Tools

## Project Layout

- `Sources/CaptureApp/`: native macOS application shell and canvas UI
- `Sources/CaptureCore/`: annotation model, rendering, export, and document state
- `Tests/CaptureCoreTests/`: unit tests for core behavior
- `Brand/`: source SVG brand assets
- `scripts/`: repeatable asset and DMG generation scripts
- `Config/`: shared and local signing configuration examples
- `Capture.xcodeproj/`: Xcode project

## Build And Run

Build from Terminal:

```bash
make
```

Build with Xcode signing disabled:

```bash
make buildlocal
```

Run tests:

```bash
make test
```

Build and open the app:

```bash
make run
```

## App Version

Capture → About Capture shows the version and build number from `Config/Version.xcconfig`.
This tracked file is the single source for Debug, Release, and release artifact naming:

```xcconfig
MARKETING_VERSION = 2026.10.3
CURRENT_PROJECT_VERSION = 2
```

Use the release date in `year.month.day` format and increment the build number for each
published build. Do not set `VERSION` in the environment or `release.env`. The release
driver reads the built app's Info.plist and verifies that it matches the configuration.

## Regenerate Assets

Brand source files live in `Brand/`.

Regenerate app icon PNGs and the DMG background:

```bash
make assets
```

Generated files are written to:

- `Sources/CaptureApp/Assets.xcassets/AppIcon.appiconset/`
- `.build/BrandAssets/`

## Signing And Release

Local release secrets live in `release.env`, which is ignored by git.

Create it from the example:

```bash
cp release.env.example release.env
```

Find your Developer ID signing identity:

```bash
security find-identity -v -p codesigning
```

Use the identity that starts with `Developer ID Application:`.

Create a notarization profile:

```bash
xcrun notarytool store-credentials "capture-notary" \
  --apple-id "you@example.com" \
  --team-id "TEAMID" \
  --password "APP-SPECIFIC-PASSWORD"
```

Set these values in `release.env`:

```makefile
SIGN_IDENTITY = Developer ID Application: Your Name (TEAMID)
NOTARY_PROFILE = capture-notary
```

Create a signed, notarized, stapled DMG:

```bash
make release
```

The final DMG is `web-page/Capture.dmg`. The release driver builds for Apple Silicon in a reusable cache, strips release symbols before signing the helper, framework, and app,
notarizes the DMG, and verifies its ticket and Gatekeeper assessment before replacing the
local download. Failed verification leaves the previous download intact.

Each run keeps its staging files, submission results, and matching dSYM files under
`.build/release/run-*/`. Previous downloads and metadata are backed up under
`docs/dmg-backups/`. The validated artifact's version, build, SHA-256, and size are written
to `web-page/release.json`; `web-page/Capture.dmg.sha256` holds the matching checksum.
These metadata files describe the built artifact; they are not version inputs.

Run `make check-release` to test release orchestration and failure handling without
credentials or Apple submissions. `make release` prepares local files only; upload the
website separately.

## Local Xcode Signing Config

For local Xcode signing settings, copy:

```bash
cp Config/LocalSigning.example.xcconfig Config/LocalSigning.xcconfig
```

`Config/LocalSigning.xcconfig` is ignored by git. The current command-line release flow signs manually after building, so `release.env` remains the source of truth for release signing.

## Updates

Choose Capture → Check for Updates… to check for a newer version and open its download or release notes. Install downloaded updates manually.

Enable Automatically Check for Updates in the Capture menu for optional daily checks. This setting is off by default.

## Agent control

Local MCP agents can annotate images in Capture's open windows. Choose **Capture → Allow Agent Control**, then **Copy MCP Configuration** to connect a client. Agent control is off by default, and edits can be undone normally.

See [MCP setup and tools](MCP.md) for connection instructions and examples.

## Editable documents and headless export

Choose **File → Save Editable Document…** to save a new `.capture` package. Open it in Finder, drop it on the canvas or use File → Open. Command-S updates the open package. Save As creates another package. Use Export for a flattened copy. Ordinary PNG and JPEG saves still work as before. If a document changed on disk, save a separate copy or reopen before editing again.

To refresh a screenshot, choose **File → Replace Source Image…** and select the new image. If its dimensions differ, Capture shows the resulting size and asks before replacing. The image scales proportionally to the original width. Annotations keep their offsets from the top left, so check their alignment. Check the new pixels for sensitive information and reapply any blur before sharing. Command-Z restores the previous image. Save still targets the original document, so use Save Editable Document to create a separate copy.

For a side-by-side comparison, open the first image and choose **File → Compare Before and After…**. Pick an image or `.capture` document for the right side. Capture opens a new document and aligns the images at the top without scaling. The two images form one background. The labels and annotations from both documents remain editable. Press Command-S to save the comparison.

### Redact a copy before sharing

Use **Blur** to mark each sensitive area. Undo or redo as needed, then choose **File → Make Blurs into Permanent Redactions** before closing the document. Capture opens a new window with every blur from this editing session replaced by opaque black pixels. It flattens all existing annotations into the image and leaves out their text, editing history and the original source file. You can add new annotations to the copy.

Reopened files contain blurred pixels without the original selection boundaries. Mark those areas again if needed. Review every edge and the rest of the copy. Press Command-S to save a new `.capture` package or export a PNG. Share only the reviewed copy. The original window, original file, clipboard and earlier exports may still contain the information. Blur and movable shapes are unsuitable for redaction.

### Command line

The app executable also works from a terminal without opening a window. From a source checkout, substitute `.build/DerivedData/Build/Products/Debug/Capture.app` for the installed app.

```sh
capture=/Applications/Capture.app/Contents/MacOS/Capture
"$capture" validate Format/examples/styles.capture
"$capture" render Format/examples/styles.capture -o styles.png
"$capture" compare Format/examples/styles.capture Format/examples/steps.capture -o review.capture
"$capture" render review.capture -o review.png
```

Validation checks the manifest and source. Comparisons require a new output path. Rendering and comparison limit the expanded canvas to 16,384 pixels per side and 32 megapixels. Use `--force` after the output path to replace a generated PNG. Exit codes are 0 for success, 1 for document or output errors and 2 for usage errors. Run `bash scripts/check_cli.sh` after a Debug build to exercise all three commands. Run this check inside the agent sandbox without elevation so an accidental GUI registration during rendering fails the check.

### Review an agent’s annotations

1. Enable [local agent control](MCP.md). Ask your agent to label the Paste, Arrow and Text controls in [this toolbar screenshot](web-page/releases/2026-09-24/capture.png) with numbered steps and a short caption, then save a new `toolbar.capture` package.
2. Open the package in Capture, press Esc to select, drag a marker and save with Command-S.
3. Ask the agent to reopen the saved package, revise the caption and save. Reopening picks up your changes.
4. From the package’s parent directory, run `"$capture" render toolbar.capture -o toolbar.png` using the executable path above. Check the image before sharing. Anyone with the editable package can remove overlays and see the underlying pixels.

To reproduce the full handoff after a Debug build, run `bash scripts/check_mcp.sh`. The test simulates the drag, compares native and CLI exports and prints the local review folder under `artifacts/verification/visual-pr/`.
