# Capture Project Memory

## Branch workflow

Always create and switch to a new branch before starting a feature or bug fix. Choose a descriptive branch name. If the name is unclear, ask the user. Never implement features or fixes directly on `master`.

## Trello workflow

Track features and bugs on the Sojoodi Apps Trello board. Search for an existing `[Capture]` card before creating one. Read its acceptance criteria and dependencies before implementation. Put new ideas in Backlog, move active work to In Progress and move verified changes to Review. Link the card in the PR. Leave Done for accepted work.

## Product Direction

Capture is a native macOS visual communication tool for developers and coding agents. Read [PRODUCT.md](PRODUCT.md) for the product direction. Preserve fast manual annotation and keep agent access local and opt-in.

Persistent product constraints:

- User-facing app name: `Capture`.
- Native Swift + AppKit.
- Elegant light-mode UI.
- Fast and minimal over feature-rich.
- Core workflow: open or paste image, annotate quickly, crop if needed, copy flattened image or export PNG (or JPEG with an image-matched background).
- Keep the [open document specification](Format/README.md), schema and examples in sync with format changes. Keep the document model and rendering shared across native, CLI and MCP workflows.
- No screenshot capture feature unless explicitly planned later.

## Iteration Planning Convention

Each implementation iteration must have a dedicated local planning document in `docs/`. Keep plans, design drafts and milestone walkthroughs in this ignored directory. Never force-add them to Git.

Commit durable product guidance, specifications, examples and regression tests. Fold reusable instructions into the README or the relevant reference guide before retiring a draft.

Filename format:

```text
YYYY-MM-DD-HH-MM-2-4-words-describing-iteration.md
```

Example:

```text
2026-06-26-09-52-wysiwyg-undo-redo.md
```

Each planning file should include:

- Summary
- Product behavior target
- Architecture changes
- UX acceptance criteria
- Automated test plan
- Manual verification plan
- Assumptions and non-goals

Older planning files remain as historical records. Do not overwrite prior iteration plans when planning a new iteration.

## Goal Structure for Iterations

When using the Goal feature for an implementation iteration, keep the objective consistent:

```text
Implement docs/<timestamped-plan-file>.md, creating focused tests and minimal meaningful commits for each milestone, then verify with xcrun xcodebuild and a screen capture artifact before marking the goal complete.
```

Expected goal milestones:

- Read the current timestamped plan.
- Implement the smallest coherent product slice from that plan.
- Add or update focused automated tests where behavior can be isolated.
- Run `xcrun xcodebuild -project Capture.xcodeproj -scheme Capture -destination 'platform=macOS' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO test`.
- Launch the built `Capture.app`.
- Capture a verification screenshot under `artifacts/verification/`.
- Commit the implementation, tests and durable documentation with short, meaningful commit messages.
- Confirm the working tree is clean before completing the goal.

## Current Architecture Notes

- Internals may still use `Capture` names for project/module targets.
- Product-facing naming should stay `Capture`.
- The canvas is AppKit/Core Graphics based.
- Annotation coordinates should remain in image space so zoom does not reduce export fidelity.
- Expensive rendering, especially blur, should be cached or applied only when needed.
- Prefer direct, understandable model changes over broad abstraction.

## MCP SDK Maintenance

- Read [MCP-SDK.md](MCP-SDK.md) before changing the MCP SDK, helper dependencies, or transport compatibility code.
- Production uses the pinned stdio-only SDK 0.12.1 in `Vendor/swift-sdk`, with its upstream license, provenance and exact source patch. Never depend on ignored `.build` experiments or modify SwiftPM checkout caches as a release strategy.
- The subset omits HTTP, the outbound client runtime and unused server-initiated features (sampling, elicitation, roots and protocol logging). Review every file in the recorded patch on upgrades. Preserve stdio request handling and inbound cancellation; run the Capture-owned SDK boundary tests as well as protocol/Codex checks.
- The subset supports Capture’s fixed tools list, text/PNG/structured results and standard JSON values. Keep literal strings unchanged, including data URLs. Preserve tool safety hints, request metadata, initialization, errors and cancellation; the six SDK boundary tests cover these retained behaviors.
- When updating the subset, pin the upstream revision, preserve its license, and record the exact exclusions and small source patch. Review upstream protocol/security changes and prefer an upstream stdio-only product if available.
- SDK upgrades require MCP protocol/lifecycle and Codex discovery checks against the actual stripped helper, plus a fresh size comparison. Preserve arbitrary JSON client capabilities; Capture uses upstream StdioTransport directly and no longer needs a normalization wrapper. Update the maintenance document and lockfile together; do not leave a local subset permanently frozen.

## UX Principles

- Tools should feel immediate.
- Drag previews are transient. After mouse-up, the user should see the actual result, not a lingering construction rectangle.
- Copy/export should not be the first time an edit appears correct.
- Toolbar and keyboard shortcuts should expose common actions without adding inspector complexity.
- If behavior differs from Skitch, document why in the relevant iteration plan.

## Product demo media

Use `artifacts/` for product demos, videos, motion graphics, and screenshot concepts. Consult the local setup guide at `artifacts/README.md` when available. Keep the entire folder private and excluded from Git, including the guide. Keep source media, compositions, and review exports together in a named project folder there. Copy approved website assets into `web-page/` when preparing them for publication.

## Release Configuration

- Distribution builds target Apple Silicon (`arm64`) only. Optimize Release binaries for size, preserve matching dSYMs outside the app, and strip the isolated candidate before signing.

- Edit `Config/Version.xcconfig` for the date-based app version and integer build number.
- Do not supply release versions through environment variables or `release.env`.
- `make release` reads and verifies built bundle metadata, signs and notarizes an isolated local candidate, then writes the validated DMG, checksum, and release.json to `web-page/`.
- Keep `release.env` limited to local signing identity and notarization Keychain profile.
- Run `make check-release` when changing release orchestration. Website deployment is separate.

## Release Preparation

When asked to prepare a release:

1. Update `Config/Version.xcconfig`: use today's local date for the date-based app version and increment the integer build number.
2. Add a new entry at the top of `web-page/release-notes.html`, dated today, with succinct functional bullets covering the changes since the previous release. Move the latest-update marker to this entry and update the page's description, social descriptions, and structured-data description.
3. Include screenshots only when they help explain the changes. Reuse relevant screenshots in the release's dated folder when available; otherwise create them if justified. Preserve historical screenshots, use accurate alt text and dimensions, and optimize displayed images. Text-only release notes are acceptable.
4. Validate the version settings, release notes, local links, and relevant tests. Commit the preparation, push the feature branch, and create a pull request against the repository's default branch with a concise summary and actual validation results.

Release preparation does not itself package or deploy the app. Keep `release.json` and the DMG checksum paired with the existing binary until `make release` generates new artifacts. Signing, notarization, website deployment, and merging the pull request remain separate actions unless requested.
