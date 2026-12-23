# numbered step markers

## Summary
Press N and click repeatedly for consecutive numbered callouts. Select to move, resize and recolor.

## Product behavior target
Press N and click repeatedly for consecutive numbered callouts. Select to move, resize and recolor.

## Architecture changes
Use center, diameter and number in draft v1. Draw in shared image coordinates and expose explicit numbers through MCP.

## UX acceptance criteria
Check placement, undo, color, size, persistence, native and CLI parity and MCP number validation.

## Automated test plan
Run the Xcode suite and exercise the following regression. Check placement, undo, color, size, persistence, native and CLI parity and MCP number validation.

## Manual verification plan
Inspect the output on macOS and check that quick raster export still works.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
