# headless document rendering

## Summary
Validate and render a document at a shell prompt without a window.

## Product behavior target
Validate and render a document at a shell prompt without a window.

## Architecture changes
Dispatch CLI verbs in the existing signed application executable before starting AppKit. Share the native document loader and image renderer.

## UX acceptance criteria
Reject malformed input and unsafe destinations, check exit codes and compare output against native export.

## Automated test plan
Run the Xcode suite and exercise the following regression. Reject malformed input and unsafe destinations, check exit codes and compare output against native export.

## Manual verification plan
Inspect the output on macOS and check that quick raster export still works.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
