# windowless agent documents

## Summary
Let trusted local agents create, edit and reopen documents without a visible window.

## Product behavior target
Let trusted local agents create, edit and reopen documents without a visible window.

## Architecture changes
Use the existing serialized socket, revision checks and opt-in control. Keep a bounded collection of windowless AgentDocuments with explicit save and close.

## UX acceptance criteria
Confirm a cold agent launch needs no editor, round-trip a package through the bundled helper and reject stale revisions and concurrent disk edits.

## Automated test plan
Run the Xcode suite and exercise the following regression. Confirm a cold agent launch needs no editor, round-trip a package through the bundled helper and reject stale revisions and concurrent disk edits.

## Manual verification plan
Inspect the output on macOS and check that quick raster export still works.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
