# Capture

Capture helps developers and coding agents explain software changes visually. A developer should be able to point at a bug in seconds. An agent should be able to prepare the same explanation overnight and leave every arrow and label ready for a person to revise.

## The first workflow to prove

Use Capture’s own toolbar as the example. Give an agent a screenshot and ask it to show a new user how to annotate and export an image.

1. The agent adds numbered steps and saves an editable `.capture` document and a PNG without opening a window.
2. The next day, a developer opens the document on a Mac, moves a marker and saves.
3. The agent reopens the document, revises a label and preserves the developer’s changes.
4. A contributor regenerates the PNG from the terminal and checks it against the native export.

The milestone succeeds when this works from a clean checkout with documented commands. The source document travels with the repository. A reviewer needs only the PNG.

## How we make product decisions

- **Keep the quick path short.** Paste, annotate and copy without choosing a file format, creating a project or setting up an agent.
- **Share editing capabilities.** A person can revise an agent’s work and an agent can revise a person’s work. Keep geometry, styles and rendering in the shared core.
- **Work locally.** Keep agent control opt-in. Core workflows require no account, hosted service or particular model provider.
- **Publish the format from day one.** An independent tool author can create a valid document using the public specification and examples alone. Version the format and explain compatibility before shipping it.
- **Fit existing tools.** Support scripts, version control and pull requests. Accept screenshots from tools developers already use. Keep the Mac interface small and native.

## Where to invest

First, agree on the [document format](FORMAT-DESIGN.md). Build native save and reopen, command-line rendering and windowless agent editing around the same model. Numbered markers can start independently.

Then try maintaining a real documentation page across a UI change. Explore replacing source images, permanent redaction, before-and-after comparisons and shared styles as that workflow exposes needs. Measure how much work it takes to revise a screenshot and whether a second contributor can reproduce the result.

## Today

The development build supports [editable documents and CLI rendering](README.md#editable-documents-and-headless-export), numbered steps and [MCP control](MCP.md) of visible and windowless sessions. See the [visual PR walkthrough](VISUAL-PR.md). Capture does not take screenshots.
