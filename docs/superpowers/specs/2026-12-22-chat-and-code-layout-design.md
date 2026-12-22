# Chat, Both, Code: the layout, and hidden panes that cost nothing — design

Stage 1 of four that improve the chat and coding workspace. It builds on the Code view
(`2026-11-04-code-view-design.md`), the Dart analysis (`2026-11-04-dart-analysis-design.md`) and
code navigation (`2026-11-05-code-navigation-design.md`).

## Intent

The user wants to choose what the window is for: only the chat, with coding closed; only coding,
with the chat closed; or both side by side. They also want the workspace to be as light as possible:
typing and scrolling stay smooth in large files, and what is not shown does not take memory or CPU.

The later stages each get their own design:

2. Typing help: our own Flutter snippets, the user's snippets in the VS Code format, signature help,
   completion in `pubspec.yaml`.
3. Quick fixes and refactorings on ⌘. ("Wrap with…", "Extract Widget", imports).
4. Rename on F2 and smaller things such as closing labels.

## Today (measured 2026-12-22, Apple M3 Pro)

- The switch above the chat has Chat and Code. There is no way to see both.
- Under Code the chat stays mounted in an `Offstage` and keeps building and laying out while the
  agent streams. Under Chat the Code view is unmounted, so it already costs nothing to draw.
- `dart language-server` starts when the remembered Dart tabs of the selected project are restored,
  even if only the chat is shown, and runs until the project is removed or the app quits. On this
  repository it took 570–1730 MB. Every project visited in a run keeps its own.
- `re_editor` colors the whole file in one background isolate after every edit, and finds the folds
  in another. Each edit is queued and outdated ones are not dropped, so work piles up. CPU time of
  80 keystrokes at 20 a second, in a profile build of a test app:

  | Lines | `re_editor` 0.10.0 | Folding alone, no colors | Latest text only, with a pause |
  | --- | --- | --- | --- |
  | 5 000 | 9.3 s, then 5.0 s more after typing | 1.6 s | 5.0 s, then nothing |
  | 20 000 | 16.2 s, then 13.6 s more | 5.5 s | 11.7 s, then 4.2 s more |

  Two runs for the first column, one for the others. The keystroke itself takes 0.1–0.6 ms and no
  frame was late in any of them, so the UI thread is not the problem; heat and late colors are.

## Goals

- Chat | Both | Code, remembered for each project like Chat | Code is now.
- A hidden chat does no build or layout work while the agent streams.
- The language server runs only for a project whose code is shown, and stops 5 minutes after the
  code was hidden.
- Coloring and folding never queue outdated work.

## Non-goals

- Anything from stages 2–4.
- Coloring only the changed part of a file. Files of 20 000 lines are rare and mostly generated;
  if coalescing proves too little in use, this is the next step.
- Hiding the sidebar or the right pane with the mode. They keep their own toggles (⌘\ and ⌘J).
- Chat on the right, stacked panes, several editors side by side.

## Approaches

### The editor (the user chose A on 2026-12-22)

- **A. Keep `re_editor` and our own LSP client.** Tabs, undo, saving and tests stay. We draw lists
  and hints ourselves.
- **B. Move to `code_forge`** (MIT). Much cheaper typing in large files (2.2–2.6 s in the same
  test), but it redraws about 120 times a second while the caret is in it (about 40% of a core when
  idle, `re_editor` 2%), had frames of 19 ms scrolling and 70 ms jumping in a 5 000-line file, has a
  major version every few weeks, and most of the Code view would be rewritten.
- **C. Monaco in a WebView** (`flutter_monaco`, MIT). Closest to VS Code, but a web process, no
  Linux, and an LSP bridge to write.

### Dropping outdated coloring (the user chose A)

- **A. A fork of `re_editor` on the user's GitHub (`sb-dor/re-editor`), with a small change to its
  background task runner.** One place fixes coloring, folding and find. New releases are taken by
  hand. The user chose a fork over a copy inside this repository.
- **B. Color in our own code** through the controller's `spanBuilder`, without a copy. Nothing to
  carry, but coloring, its isolate and the "no blink" logic become ours, and folding still queues
  (5.5 s of the 16.2 s at 20 000 lines).

## What the user sees

### The switch

**Chat | Both | Code** ("Чат | Оба | Код") above the panes, where Chat | Code is now. ⌘1, ⌘2 and ⌘3
choose them; they do nothing without a project or on the Skills and Settings screens.

```
Chat:  [sidebar |            chat             | right pane]
Both:  [sidebar |  chat  ┃ explorer | editor  | right pane]
Code:  [sidebar |      explorer | editor      | right pane]
```

- The mode is remembered for each project, and follows the user to another project, as now.
- Opening a file from Changes or Run switches Chat to Code, as now. In Both it opens beside the
  chat. Clicking an edit in the chat opens it in Changes in every mode, as now.
- Selecting a project in the sidebar opens its newest chat in Chat and Both, not in Code.
- Switching modes loses nothing: the draft, the chat's scroll position, tabs, carets, editor scroll
  and find come back as they were. Between Both and Code the editor is not rebuilt from scratch.

### Both

- A divider between the chat and the code sets the chat's width. The width is one app-wide setting,
  as the right pane's is: 420 px by default, and at least 320. It is stored when the drag ends. When
  the window grows, the code gets the extra room.
- The editor keeps at least 320 px. When room is short, each step below gives only what is missing,
  and the next one starts when it is not enough; nothing stored is changed, and everything returns
  with the room:
  1. the chat narrows, down to 320;
  2. the right pane narrows, down to its minimum (340);
  3. the explorer hides, and the chat takes back what it can of its stored width (⌘P still opens
     files);
  4. the right pane takes the code's place: the window looks as in Chat until the pane is closed or
     there is room again. The mode stays Both.
- The smallest window (900 px) with the sidebar leaves 663 px, enough for the chat and an editor.
- While the user has never opened or closed the right pane, in Both it is open by default only if
  steps 3 and 4 are not needed.

In Code the same rules hold without the chat: the right pane narrows, then the explorer hides. That
is always enough. Today the editor can shrink to about 80 px there.

### Hidden panes

- Back in Chat or Both, the chat shows everything that arrived meanwhile, in the same frame. A chat
  that was at the bottom is at the bottom.
- When the code is shown again after the server slept, the file and the last known errors are there
  at once, and the colors a moment later, as at any opening of the Code view now. The footer shows
  "Analyzing…" until the server is back (about 7 s on this repository); errors fixed meanwhile
  disappear then. Until then completion and hover docs are empty, as at the first start.

## How it works

### Modes

- `CodeViewMode` gets `both`. It is stored by name in the existing text column, so the schema does
  not change; only the column's comment does. An older FAgent reads `both` as Chat.
- `AppSettings.chatPaneWidth`, next to `rightPaneWidth`, with a minimum, a default and tolerant JSON
  reading. It has no fixed maximum: the room available limits what is shown.
- The width rules are one pure function or class of the workspace feature (available width, stored
  widths, visibility and mode in; the width of every pane, and whether the explorer and the code
  show, out), so they are tested without widgets. `WorkspaceRightPane` takes its
  limits from it instead of `kMinChatWidth` alone.
- The chat keeps its place in the widget tree in all three modes, and the Code view in Both and
  Code while it is on screen; off screen it is unmounted, as now. Neither is recreated by a mode change.
- Only the panes in view can take focus. When the pane with focus hides, focus goes to the visible
  one: the composer, or the editor of the active tab.

### Hidden chat

- While the chat is hidden (a disabled `TickerMode`, which the chat's drop target already reads),
  the chat screen returns the widget it built last, so streaming neither builds nor lays out the
  feed. Shown again, it builds once from the current state. This also covers the Skills and Settings
  screens.
- Only drawing pauses. The chat's controllers, the queue, saving and notifications go on.

### The language server

- `CodeWorkspace` learns whether its code is shown: its project is selected and the mode is Both or
  Code. The Skills and Settings screens do not count as hiding it.
- Shown, with at least one Dart file open: the server starts, or keeps running. Restored tabs of a
  project in Chat start nothing.
- Hidden for 5 minutes: the repository stops the server and keeps the list of open files with their
  current text; the status goes back to idle and the published errors stay. Shown before that, the
  timer is dropped and nothing restarts.
- A project with an unsaved Dart file does not sleep, because saving it formats it through the
  server. It sleeps once that file is saved or closed and 5 minutes have passed since it was hidden.
- Sleeping during a start and waking during a stop end in the last state asked for, with never two
  servers for one project. `dispose` cancels the timer and kills the server as now.
- A new server may say nothing about a file that has no errors any more. So when its first analysis
  after waking or Restart ends, the errors of every file it did not report on are dropped, in the
  tabs and in the explorer.
- A save in the seconds while the server wakes up is not formatted.
- An unavailable server stays unavailable until Restart, as now.

### Our fork of `re_editor`

- The branch `latest-only-tasks` of `sb-dor/re-editor` starts at the commit that equals release
  0.10.0 (`0a2a7d8`; upstream's `main` has unreleased changes) and adds one commit with the fix.
  `pubspec.yaml` pins that commit, as it does for `control`. To take a new release: branch from its
  commit, cherry-pick the fix, run the package's tests and ours, pin the new commit.
- The task runner keeps one running task and one waiting task. A new one replaces the waiting one.
  After a task it pauses for as long as the task took, at most 500 ms, so typing uses about half of
  the isolate's time. The last text is always processed. An error in a task does not stop the next.
- The first task after a quiet spell starts at once, so a single edit is colored as fast as now.
- Offering the fix to the package's author is the user's decision and not part of this stage.

## Done when

- Tests, mirroring `lib/`: the width rules of Both and Code at 900, 1100, 1219 and 1512 px with
  and without the sidebar and the right pane; the three modes, shortcuts, restore and carrying the mode; state kept
  over every switch; no feed build while hidden and one on return; the server starting, sleeping,
  waking, dropping errors fixed while it slept, the unsaved exception, the races and `dispose`, with the scripted LSP process and fake
  time; the task runner's latest-only rule, pause and error handling.
- `flutter analyze` is clean and the full `flutter test` passes. New strings are in `intl_en.arb`
  and `intl_ru.arb`.
- Measured again with the same test app and `ps`, before and after: 80 keystrokes in 5 000 lines
  take at most 6 s of CPU and leave no more than 1 s of work behind; no late frames; no language
  server process for a project in Chat, and none 5 minutes after the code was hidden.
- `docs/PLAN.md` lists the stage under "Вид «Код»".

## Left to the builder

Names and file layout within the project's rules, the divider widget (sharing the existing
handles), how the window's build passes widths down, and where the test app for the measurements
lives (outside the repository).
