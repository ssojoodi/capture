# Open document format

## Summary
Publish version 1 and implement its portable value model in CaptureCore.

## Product behavior target
A third party can author an editable directory package with JSON and PNG. A Swift client can read it, move a mark and write a new package.

## Architecture changes
Keep the format independent of AppKit windows. Use top-left pixel geometry, ordered typed marks, fixed asset names, bounded decoding and version dispatch.

## UX acceptance criteria
No changes to existing app flows. Preserve IDs, stacking order, styles and image bytes. Reject unsupported versions and unsafe assets without modifying input.

## Automated test plan
Check hand-authored fixtures with an independent schema validator and Swift. Exercise round trips, bad geometry, compatibility, malformed images, links and destination collisions. Run Xcode and native window checks.

## Manual verification plan
Copy a package and inspect a one-arrow diff. Check missing image and unsupported font behavior. Launch Capture and inspect a native verification screenshot.

## Assumptions and non-goals
Use the agreed directory, lossless PNG and JSON format. Defer UI, CLI, MCP integration, rendering and migration of existing app state.
