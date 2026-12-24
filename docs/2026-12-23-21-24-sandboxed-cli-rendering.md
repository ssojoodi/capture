# Sandboxed CLI rendering

## Summary
The CLI reused the editor loader. Creating an NSImage from a CGImage requested a snapshot context, queried menu bar state and reached _RegisterApplication. The Codex sandbox aborted the process with SIGABRT before export. Starting the command before NSApplication initialization alone did not prevent this.

## Product behavior target
Render valid packages without requiring WindowServer access or an application registration session.

## Architecture changes
Use ImageIO and the shared Core Graphics compositor without loading an editor document. Keep native PNG fidelity.

## UX acceptance criteria
Run the actual app executable inside the Codex sandbox. Check all mark types, native output parity and ordinary exit codes for invalid input.

## Automated test plan
Run the Xcode suite and exercise the following regression. Run the actual app executable inside the Codex sandbox. Check all mark types, native output parity and ordinary exit codes for invalid input.

## Manual verification plan
Render the original toolbar package to a separate file in the unprivileged sandbox. Compare it byte-for-byte with the prior unrestricted export. The 2520 × 790 toolbar with 25 marks matched. Run the CLI script separately from the native window checks so elevated GUI access cannot mask a crash.

## Assumptions and non-goals
Keep v1 editable during development. No release or deployment.
