# Undo a turn (stage 2) Implementation Plan

**Goal:** the user takes back what a turn, and every later one of the chat, did to the files; and can take
that back too.

**Architecture:** the observer of a turn, which already lists the changed files, also writes a git tree of
the project before and after the turn into the app's folder. The ids of the trees go into the `turn_files`
event. A pure plan follows each file through the steps of the chat: it goes back to its state before the
**first** step that touched it, and a gap between two steps means that somebody else edited it. A restore is
a step of the journal itself (`restored_files`), so undoing it is the same operation.

**Spec:** `docs/superpowers/specs/2026-12-28-claude-code-parity-design.md`, stage 2.

## Constraints

- The repository of the user is never written to: own index, own object folder, no hooks, no refs.
- A snapshot that fails or takes over 10 seconds is left out: the turn goes on, without "Restore".
- Only the selected files are touched. What stands in the way of one (a folder, a link) is left alone, and
  the file is reported as not restored.
- What the user saw is what happens: a file that changed after the list was made stops the restore.
- The note for the agent goes with the next prompt only, and names the net result.

## Review focus

- A file edited by the user between two turns, or after the last one, comes unselected.
- A file that became a folder, a folder that became a file, links, the executable bit, submodules.
- Restore, undo, restore again; a restore of an older turn after a restore of a newer one.
- A prompt sent, or an agent of another chat working, while files are being restored.
- Snapshots of a deleted chat go; those of a new chat are never taken for one of them.

## Tasks

- [x] **1. Snapshots.** `lib/turn_files/data/git_snapshots.dart` (`take`, `changes`, `files`, `write`,
  `missing`, `clean`), `snapshot_cleanup.dart`; the observer adds `before` and `after`, and files a turn
  created and committed itself. Tests on real repositories.
- [x] **2. The plan.** `lib/turn_restore/models/restore_plan.dart`: `planRestore(steps, now)`. Pure tests.
- [x] **3. The restore.** `AgentHub.whileIdle`, `restored_files` in the journal, the note in
  `lib/_core/acp/restored_files.dart`, `TurnRestoreRepository`. Tests with a repository and the fake agent.
- [x] **4. The chat.** `RestoredFilesItem`, the button of the files card, the card of a restore with "Undo",
  the dialog, the Changes tab. Widget tests.
- [x] **5. Checks.** Full suite, analyze, a build of a copy, a review, README, PLAN.md.
