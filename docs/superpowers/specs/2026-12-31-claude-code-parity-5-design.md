# More of Claude Code in flarness, part 5

Date: 2026-12-31. The everyday things of Claude Code Desktop that a look through flarness still missed, after
`2026-12-31-claude-code-parity-4-design.md`. Decided without the user, who asked to go on alone.

## Stage 1. Copying from an answer

A block of code in an answer has a "Copy" button in its corner while the pointer is over it. An answer of
the agent has one too, under its text: it copies the Markdown as the agent wrote it. The icon becomes a
tick for two seconds. Text can be selected as before.

## Stage 2. Links that work

A link in an answer opens: `http`, `https` and `mailto` in the system's app, a file of the project in the
Code view, on its line. Files are written as `lib/a.dart`, `lib/a.dart:12`, `lib/a.dart#L12` or a full
path. The same goes for a path in inline code, when it has a known extension of a text file and a folder
in front or a line behind it. Files outside the project's folder and other schemes do not open. A file that
is not there is told in a message. In a chat with its own copy the paths are those of the copy.

## Stage 3. The Mac stays awake while an agent works

A switch in Settings, on by default: while at least one agent works, the Mac does not go to sleep by itself.
The display may. It is `caffeinate -i -w <pid of flarness>`, so nothing is left behind when the app
ends. An agent that waits for the user keeps nothing awake. macOS only.

## Stage 4. The size of the window's contents

⌘+ and ⌘− draw everything in the window larger and smaller, ⌘0 gives the usual size back; also in Settings →
Appearance. From 80 % to 150 %, in steps of 10, and never so large that the window has less room than the
smallest window has. It is kept.

The whole window is scaled, as Claude Desktop does it, not only the text: rows and buttons have fixed
heights, and larger text alone would be cut off.

## Stage 5. The way back to the terminal

"Copy the command for the terminal" in the menu of a chat of Claude Code or Codex: `cd <folder> && claude
--resume <id>` or `codex resume <id>`. The counterpart of "Continue a session…".

## Not taken

- A terminal inside the app: a pane of its own with a pseudo-terminal, too much for one night.
- Side by side diffs: the pane beside the chat is too narrow for them.

## For every stage

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README
and `docs/PLAN.md` updated.
