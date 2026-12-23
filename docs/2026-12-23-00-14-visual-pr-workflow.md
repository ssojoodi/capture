# visual pr workflow

## Summary
Use a real Capture toolbar screenshot to explain paste, arrow and text in a PR.

## Product behavior target
Use a real Capture toolbar screenshot to explain paste, arrow and text in a PR.

## Architecture changes
Use the isolated MCP client to prepare numbered marks, native AppKit mouse events to revise a mark, and the CLI to regenerate a PNG.

## UX acceptance criteria
Check stable IDs and unchanged source bytes. Reopen through MCP, revise the label and compare GUI and CLI exports. Keep generated artifacts private.

## Automated test plan
Run the Xcode suite and exercise the following regression. Check stable IDs and unchanged source bytes. Reopen through MCP, revise the label and compare GUI and CLI exports. Keep generated artifacts private.

## Manual verification plan
Inspect the output on macOS and check that quick raster export still works.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
