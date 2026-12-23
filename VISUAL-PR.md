# Review a screenshot change

The sample uses a [published Capture screenshot](web-page/releases/2026-09-24/capture.png) at 2400 × 1610. It shows an earlier toolbar. The goal is to teach a contributor to paste a screenshot, draw an arrow and add a label.

## Try it with an agent

Enable [local agent control](MCP.md) and give a connected agent this task. Work in a fresh directory and substitute absolute local paths.

> Use Capture MCP to create a windowless document from the September 24 screenshot. Add three blue steps at (151, 228), (350, 228) and (578, 228), each 86 pixels across. Add the label “Paste → Select → Text” at (750, 185) in an 890 × 88 box. Save toolbar.capture, export before.png and close the session.

The middle marker deliberately points at Select. Open the package in Capture, drag marker 2 under Arrow and press Command-S. Close the window. Ask the agent to reopen the saved package, inspect it, change only the label to “Paste → Arrow → Text”, save and close. The second marker should remain where you placed it.

Regenerate the review image from the directory containing the package.

```sh
capture=/Applications/Capture.app/Contents/MacOS/Capture
"$capture" validate toolbar.capture
"$capture" render toolbar.capture -o toolbar.png
```

## Example pull request description

```markdown
### Explain the annotation sequence
The second marker now points to Arrow. The caption and all three markers follow the same order.

![Capture toolbar with steps under Paste, Arrow and Text](toolbar.png)

To revise the instructions, edit `toolbar.capture` and regenerate `toolbar.png`. Check that the source image stays unchanged when moving a marker.
```

Link the image from the branch or attach it to the PR. Check that the screenshot and underlying document are safe to share before publishing either.

## Automated reproduction

Run the following from a clean checkout on a Mac with a graphical session and Xcode.

```sh
xcrun xcodebuild -project Capture.xcodeproj -scheme Capture -destination 'platform=macOS' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO test
bash scripts/check_mcp.sh
```

The [test client](scripts/visual_pr.py) sends real MCP requests to the bundled helper. A test app with isolated preferences simulates the reviewer’s drag using native mouse events. It checks stable IDs, unchanged source bytes and the corrected marker after the label edit. The CLI and editor must produce byte-identical PNGs on the same Mac. The test prints a fresh folder under `artifacts/verification/visual-pr/` containing the editable package, original export and revised export. These local review files stay out of Git.
