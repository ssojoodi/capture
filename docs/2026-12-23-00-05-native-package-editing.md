# native package editing

## Summary
Save editable work explicitly and reopen through File, drop or Finder. Keep existing raster Save and Export.

## Product behavior target
Save editable work explicitly and reopen through File, drop or Finder. Keep existing raster Save and Export.

## Architecture changes
Map top-left geometry and sRGB colors in CaptureCore, retain original PNG bytes and check the on-disk snapshot before atomic replacement.

## UX acceptance criteria
Reopen all five mark types, edit and save twice. Reject stale writes and preserve the source when only annotations change.

## Automated test plan
Run the Xcode suite and exercise the following regression. Reopen all five mark types, edit and save twice. Reject stale writes and preserve the source when only annotations change.

## Manual verification plan
Inspect the output on macOS and check that quick raster export still works.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
