# Chat, Both, Code Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The window shows the chat, the code, or both side by side, and a pane that is not shown
costs no drawing work and, after 5 minutes, no language server.

**Architecture:** A pure `WorkspaceLayout` decides which panes fit; the workspace widgets only follow
it. `CodeWorkspace` knows whether its code is shown and puts its analysis repository to sleep.
`re_editor` 0.10.0 comes from the fork `sb-dor/re-editor` with a latest-only background task runner.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, `control`, freezed, gen-l10n, `re_editor`,
`dart language-server`.

**Spec:** `docs/superpowers/specs/2026-12-22-chat-and-code-layout-design.md`

## Global Constraints

- Minimum widths: chat 320, editor 320, right pane 340. Chat width in Both: 420 by default, app-wide.
- The server stops 5 minutes after the code was hidden; never while the project has an unsaved Dart
  file.
- Task runner: one running, one waiting; pause as long as the task took, at most 500 ms.
- Switch labels: "Chat" / "Both" / "Code", "Чат" / "Оба" / "Код". Shortcuts ⌘1, ⌘2, ⌘3.
- Colors only from `context.colors`; generated files are never edited; lints are not silenced.
- Repo text in English (`docs/PLAN.md` stays Russian, as it is).
- The work happens in a separate clone on the branch `chat-and-code-layout`; commit there, one task at
  a time. The user's own checkout gets the finished change uncommitted. Never touch that checkout.
  A task ends with its tests passing and `flutter analyze` clean.
- Never hot reload or restart the user's running FAgent.

## Review Focus

- The window is narrowed until the code gives way, then widened, with unsaved edits in a tab: the
  text, the caret and undo are still there. Pinned in Task 3.
- Esc pressed in the editor in Both must not stop the agent working in the chat beside it. Pinned in
  Task 3.
- A file dropped on the code half in Both must not be attached to the chat. Pinned in Task 3.
- A permission request that arrives while the chat is hidden is on screen when the chat returns.
  Pinned in Task 4.
- Chat → Code → Chat → Code pressed quickly while the server is still starting: one server, and the
  file is analyzed. Pinned in Task 5.

---

### Task 1: Our fork of `re_editor` drops outdated work

**Files:**
- In the fork (branch `latest-only-tasks` from `0a2a7d8`, release 0.10.0): create
  `lib/src/latest_task.dart`, `test/latest_task_test.dart`; modify `lib/src/_isolate.dart`
- Modify: `pubspec.yaml` (git dependency at `c48fdf47`), `CLAUDE.md` ("Dependencies")

**Interfaces:**
- The public API of `re_editor` does not change.

- [x] **Step 1:** Fork, branch from the commit whose `lib/` equals the release.
- [x] **Step 2:** Failing tests of `LatestTask`: runs at once, keeps only the latest, pauses as long
  as the task took and at most `maxPause`, survives a failing task and callback, `close`.
- [x] **Step 3:** Implement, measure, commit and push to the fork.
- [x] **Step 4:** Pin it in FAgent; `flutter analyze` and the full `flutter test` pass.

### Task 2: The mode, the setting and the width rules

**Files:**
- Modify: `lib/code_view/models/code_view_state.dart`,
  `lib/_core/database/tables/code_view_state_table.dart` (comment only),
  `lib/app_settings/models/app_settings.dart`, `lib/_core/constant/window_constants.dart`
- Create: `lib/workspace/models/workspace_layout.dart`
- Test: `test/workspace/workspace_layout_test.dart`, `test/app_settings/app_settings_test.dart`,
  `test/code_view/code_view_state_repository_test.dart`

**Interfaces:**
- Produces:
  - `enum CodeViewMode { chat, both, code }`
  - `AppSettings.chatPaneWidth` (`minChatPaneWidth = 320`, `defaultChatPaneWidth = 420`), in
    `copyWith`, JSON, `==` and `hashCode`
  - `kMinEditorWidth = 320`, `kPaneDividerWidth = 5`
  - ```dart
    @immutable
    class WorkspaceLayout {
      /// [available] is the width right of the sidebar; [rightPaneVisible] is the setting
      /// (`null`: never toggled) and [wide] whether the window opens the pane by default.
      factory WorkspaceLayout.of({
        required double available,
        required CodeViewMode mode,
        required double explorerWidth,
        required double rightPaneWidth,
        required bool? rightPaneVisible,
        required bool wide,
      });
      final bool chatVisible, codeVisible, explorerVisible, rightPaneVisible;
      /// The widest the right pane may be drawn or dragged.
      final double rightPaneMaxWidth;
      /// The chat's width when [centre] is left for the chat and the code.
      double chatWidth({required double centre, required double stored});
    }
    ```

The rule: with the explorer shown, then without it, the panes fit when every one has its minimum
(explorer = its stored width, plus a divider for each pair). The first that fits wins. When neither
does in Both, `codeVisible` is false and the rest is as in Chat. `rightPaneMaxWidth` is what the
minimums of the others leave, so the chat narrows before the right pane does.

- [x] **Step 1: Write the failing layout test**, a table (chat 420, explorer 240, right pane 380
  stored; "sidebar" takes 237 of the window; "code" is the explorer and the editor together; "–" is
  hidden):

  | Mode | Window | Sidebar | Right pane | chat | explorer | code | right pane |
  | --- | --- | --- | --- | --- | --- | --- | --- |
  | both | 900 | yes | off | 338 | – | 320 | – |
  | both | 900 | no | off | 330 | shown | 565 | – |
  | both | 1100 | yes | off | 420 | – | 438 | – |
  | both | 1219 | yes | off | 412 | shown | 565 | – |
  | both | 1512 | yes | off | 420 | shown | 850 | – |
  | both | 900 | yes | on | 320 | – | – | 343 |
  | both | 1100 | yes | on | 483 | – | – | 380 |
  | both | 1100 | no | on | 395 | – | 320 | 380 |
  | both | 1219 | yes | on | 602 | – | – | 380 |
  | both | 1222 | yes | on | 320 | – | 320 | 340 |
  | both | 1219 | no | on | 420 | – | 414 | 380 |
  | both | 1512 | yes | on | 325 | shown | 565 | 380 |
  | code | 900 | yes | off | – | shown | 663 | – |
  | code | 900 | yes | on | – | – | 320 | 343 |
  | code | 1100 | yes | on | – | – | 483 | 380 |
  | code | 1219 | yes | on | – | shown | 602 | 380 |
  | chat | 900 | yes | on | 320 | – | – | 343 |

  And the default (`rightPaneVisible: null`, `wide: true`): open in Both at 1512 with the sidebar,
  closed at 1219 with it; open in Chat and Code at 1100.
- [x] **Step 2: Write the failing setting tests**: `chatPaneWidth` defaults to 420, 10 is read as
  320, `'x'` and NaN as 420, survives JSON and `copyWith`; and the repository test: `both` survives
  save and load.
- [x] **Step 3:** Run the three files: fail. Implement. `dart run build_runner build`. Run: pass.
- [x] **Step 4:** `flutter analyze`: every `switch` or comparison on the mode the analyzer reports is
  settled in Task 3; nothing else.

### Task 3: Chat | Both | Code on screen

**Files:**
- Create: `lib/_core/widget/pane_divider.dart`
- Modify: `lib/workspace/widgets/workspace_widget.dart`, `workspace_chat_area.dart`,
  `workspace_right_pane.dart`, `workspace_config_widget.dart`, `workspace_shortcuts.dart`,
  `workspace_title_bar.dart`, `lib/code_view/widgets/code_view.dart`,
  `lib/_core/localization/intl_en.arb`, `intl_ru.arb`
- Test: `test/code_view/code_view_both_test.dart` (new), `code_view_switch_test.dart`,
  `code_view_open_test.dart`, `test/workspace/workspace_shell_test.dart`

**Interfaces:**
- Consumes: `WorkspaceLayout`, `CodeViewMode.both`, `AppSettings.chatPaneWidth`.
- Produces:
  - `PaneDivider({required ValueChanged<double> onDrag, VoidCallback? onDragEnd, super.key})`, 5 px,
    taken from `CodeView`'s `_Divider`; keys `code-explorer-divider` and `chat-code-divider`
  - `CodeView(showExplorer: bool = true)`
  - `WorkspaceChatArea({required WorkspaceLayout layout})`
  - on `WorkspaceConfigWidgetState`: `WorkspaceLayout layoutFor(double windowWidth)`,
    `void setCodeMode(CodeViewMode mode)`, `void setChatPaneWidth(double width)`
  - localization key `codeViewBoth`

- [x] **Step 1: Write the failing widget tests** (1512×800 unless said, `pump` as in
  `code_view_switch_test.dart`):
  - `Both shows the chat beside the explorer and the editor`: `PromptComposer` and `CodeExplorer`
    are both found; the chat is 420 wide and left of the explorer; in `ru` the segment reads "Оба".
  - `the divider sets the chat width for every project`: drag +50 → 470, stored in settings once,
    at the end; the other project shows 470; drag −400 → 320.
  - `⌘1, ⌘2 and ⌘3 choose the mode`, also with the composer and the editor focused; nothing without a
    project or on Settings.
  - `switching keeps the draft, the scroll, the tab and the caret`: Chat → Both → Code → Both →
    Chat; the element of `ChatScreen` is the same throughout, that of `CodeEditorView` is the same
    from Both to Code and back.
  - `a narrow window hides the code and brings it back`: Both with an unsaved edit and the right pane
    open, 1512 → 1100 → 1512: `CodeView` found, not found, found; the text is the edited one, undo
    restores the original, the mode was `both` all along.
  - `Esc in the editor leaves the agent running`: a running chat in Both, the editor focused, Esc →
    the agent got no cancel; the same key in the composer cancels as now.
  - `a drop on the code is not attached to the chat`: a `DropZoneEvent$Drop` inside the code half
    adds no file; inside the chat half it does.
  - `a file opened from Changes stays in Both, and switches Chat to Code`.
  - `the sidebar opens the newest chat in Both`, and not in Code (as now).
  - `the hidden pane gives its focus to the visible one`: composer focused, ⌘3 → the editor has it;
    ⌘1 → the composer has it.
  - `the first toggle of the right pane does what is seen`: Both at 1300 with the sidebar and the
    setting `null` (closed by default): ⌘J opens it; at 1512: closes it.
- [x] **Step 2:** Run `flutter test test/code_view/code_view_both_test.dart`: fails.
- [x] **Step 3: Implement.**
  - `workspace_widget.dart` builds from `layoutFor(...)` in its `LayoutBuilder`, and also listens to
    the selected project's tabs (mode and explorer width).
  - `toggleRightPane` and `openChange` take "is it open" from `layoutFor`, not from
    `kWideWindowWidth`.
  - In `workspace_chat_area.dart` the chat is always the first child of one row, inside the same
    widgets, so its element survives; it takes `layout.chatWidth(...)` in Both, the whole width in
    Chat, and is `Offstage` with `TickerMode` and `ExcludeFocus` in Code. The width follows the drag
    in local state and is stored at its end, as the right pane does.
  - `selectProjectFromSidebar` skips the chat only for `code`; `openInCode` sets `code` only from
    `chat`.
- [x] **Step 4:** The new file, `test/code_view`, `test/workspace` and `test/app_settings`: pass.
  `flutter analyze`: clean.

### Task 4: A hidden chat does not build

**Files:**
- Modify: `lib/chat/widgets/chat_screen.dart`
- Test: `test/chat/chat_hidden_test.dart` (new)

**Interfaces:**
- Consumes: `TickerMode.valuesOf(context).enabled`, set by Task 3 and by `workspace_widget.dart`.
- Produces: nothing for later tasks.

- [x] **Step 1: Write the failing tests** (a chat with a scripted agent under a `TickerMode` the test
  switches):
  - `a hidden chat neither builds nor lays out while the agent streams`: hidden, 50 message chunks
    arrive, a pump after each → `ChatFeed`'s element was not rebuilt
    (`debugOnRebuildDirtyWidget`) and no layout was scheduled.
  - `shown again it has everything at once`: after one pump the last chunk's text is found, and the
    feed is at its bottom.
  - `a permission request that came while hidden is there`: its card is found after one pump and
    Enter answers it.
  - `a chat first opened while hidden builds when shown`.
- [x] **Step 2:** Run: the first fails.
- [x] **Step 3:** In `_ChatScreenState`, keep the widget the `StateConsumer`'s builder returned last
  and return that same instance while tickers are disabled. A chat that has none yet builds once.
- [x] **Step 4:** `flutter test test/chat test/workspace`: pass. `flutter analyze`: clean.

### Task 5: The language server follows the code

**Files:**
- Modify: `lib/code_view/data/dart_analysis_repository.dart`,
  `lib/code_view/controller/code_workspace.dart`,
  `lib/workspace/widgets/workspace_config_widget.dart` (`_followCodeWorkspace`),
  `lib/code_view/models/dart_analysis_status.dart` (comment of `idle`),
  `test/support/memory_dart_analysis_repository.dart`
- Test: `test/code_view/dart_analysis_repository_test.dart`,
  `test/code_view/code_workspace_sleep_test.dart` (new), `test/code_view/code_diagnostics_test.dart`

**Interfaces:**
- Produces:
  - on `IDartAnalysisRepository`: `Future<void> sleep()`, `void wake()`, and
    `Stream<Set<String>> get analyzed` — once for every started server, when its first analysis
    ends: the files it has published diagnostics for (closed in `dispose`)
  - on `CodeWorkspace`: `set selected(bool value)`,
    `static const Duration sleepAfter = Duration(minutes: 5)`
- A repository is awake until told otherwise, so its present tests stand.

- [x] **Step 1: Write the failing repository tests** with `ScriptedLspProcess`:
  - `open while asleep starts nothing; wake starts with the current text`: sleep, open `a`, change to
    `ab`, wake → one process, `didOpen` with `ab`.
  - `sleep stops the server`: `shutdown` sent, the process exited, status `idle`, the diagnostics
    stream still open.
  - `sleep during the start leaves no process`; `wake during the stop starts one after the old one
    exited`; `sleep, wake, sleep, wake at once ends with one running process and the file open`.
  - `dispose while asleep and while falling asleep completes`, no process alive.
  - `an unavailable analysis stays unavailable after sleep and wake`.
  - `analyzed tells the files the first analysis reported on, once`: not again on the second analysis;
    again after `restart()`.
- [x] **Step 2: Write the failing workspace tests** (`testWidgets` clock or `fakeAsync`, the memory
  repository recording `sleep` and `wake`):
  - `restored Dart tabs in Chat start nothing`; `Both wakes it`, `Code wakes it`.
  - `Chat for 4:59 and back: no sleep`; `for 5:00: one sleep`.
  - `another project selected counts as hidden`.
  - `an unsaved Dart file puts the sleep off until it is saved` (hidden 6 minutes, then saved → sleep
    at once); an unsaved Markdown file does not.
  - `errors the new server does not report are dropped`: errors in `a.dart` and `b.dart`, sleep, wake,
    `analyzed` with `{b.dart}` → `a.dart` has none in its tab and in `filesWithErrors`, `b.dart`
    keeps its own.
  - `dispose cancels the timer`.
- [x] **Step 3:** Run both files: fail. Implement. The repository keeps the wanted state (awake or
  asleep) and one running transition that repeats until the real state matches it; `restart()` uses
  the same path. `CodeWorkspace` starts asleep; shown means `selected` and a mode other than `chat`.
- [x] **Step 4:** `flutter test test/code_view test/workspace`: pass. `flutter analyze`: clean.

### Task 6: Measure, document, verify

**Files:**
- Modify: `docs/PLAN.md` (under "Вид «Код»"), and `README.md` if it lists the shortcuts or the switch
- Outside the repository: the test app in the session's scratchpad

- [x] **Step 1:** Point the test app at the fork, build it in profile, run it twice for
  5 000 and 20 000 lines, one run at a time. Expected at 5 000 lines: 80 keystrokes take at most 6 s
  of CPU, the next phase shows at most 1 s more than without coloring (0.8 s), no late frames.
- [x] **Step 2:** `DART_LSP_TEST=1 flutter test test/integration/dart_analysis_test.dart` with one new
  case on the real server: sleep ends the process (`ps`), wake reports the same error again.
- [x] **Step 3:** Add to `docs/PLAN.md`: the stage with its spec, and stages 2–4 unticked.
- [x] **Step 4:** `dart format --set-exit-if-changed lib test`, `flutter analyze`, the full
  `flutter test`: clean and passing. `git status`: only this plan's files.
- [x] **Step 5:** A fresh review of the whole change against the spec; fix what it finds.
- [ ] **Step 6:** Tell the user it is ready and that FAgent must be restarted to see it. Do not
  restart it. Report the measured numbers and anything not verified on screen.
