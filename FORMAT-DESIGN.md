# How should a .capture document travel?

This is a design discussion. The commitment is an open, versioned specification that anyone can implement without installing Capture. The container and schema are still open.

## One file to a Mac user, separate assets to Git?

Consider a pull request that moves one arrow on a large screenshot.

| Candidate | What changes in Git | What a reviewer needs to copy |
| --- | --- | --- |
| Directory package with JSON and source PNG | Just JSON if the image is unchanged and previews stay out of source control | The whole directory, shown as one document in Finder after registration |
| JSON referencing a sibling image | Just JSON | Both files with their relative paths intact |
| Single JSON file with embedded pixels | A text edit in a file containing a large encoded image | One file |

Start by testing a directory package with `document.json` and `source.png`. Generate previews on demand. A package keeps the source nearby and lets a reviewer inspect a small diff. Some upload tools handle only individual files, so test the actual handoff before committing to this choice.

## Decisions before version 1

- **Coordinates and text.** Should stored geometry use the top-left pixel coordinates of the existing MCP interface? Define orientation, negative positions, ordering, stable IDs, font fallback and rounding. Specify where pixel equality is expected.
- **Privacy.** Which edits change source pixels? Today crop flattens annotations and blur edits pixels. Define what survives reopening. A sanitized document must exclude recoverable originals, thumbnails and history. Treat blur and permanent redaction separately.
- **Compatibility and safety.** Define version handling, unknown annotations and limits on decoded images. Decide how readers reject unsafe asset paths and unsupported edits without losing data.
- **Independent authorship.** Publish a schema, valid and invalid examples, expected renders and reuse terms. Document validation that works without Capture or MCP.

## First review exercise

Have someone write a document from the draft alone, move one arrow and inspect the diff. Copy it to another checkout and test a missing image, a missing font and a newer format version. Record the expected results before implementing a reader.
