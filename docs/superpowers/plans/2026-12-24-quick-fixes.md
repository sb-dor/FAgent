# Quick Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ⌘. opens a menu at the caret with the server's fixes and changes ("Wrap with…", imports,
"Extract…"); a light bulb shows where there is something to fix.

**Architecture:** The LSP client learns code actions and the commands that answer with an edit.
`CodeActionsController` (one per document, free of widgets) decides what is asked, shown and chosen,
and returns the edits. The editor widget hands them to `DartCompletionController`, which applies them
and owns the snippet that may follow. The two controllers do not know each other.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, gen-l10n, `re_editor` (our fork, unchanged),
`dart language-server`. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-24-quick-fixes-design.md`

## Global Constraints

- Dart files of the project only. Read-only Dart files: ⌘. says "Read-only", no light bulb.
  `pubspec.yaml` and all other files behave exactly as today.
- A change touches the open file only and is one undo step. An action that names another file is not
  listed; a command that answers with one changes nothing and says so.
- An answer that comes after an edit or a caret move, or when the code is not shown any more, is
  dropped. A change is applied only to the text it was made for.
- "Sort Members" and every command not named in Task 1 are left out. `dart.logAction` is never sent.
- The light bulb asks at most once per stop of the caret, 300 ms after it, and never on a line without
  a diagnostic.
- No more late frames than before when the caret moves through a 5,000-line file with errors.
- Colors only from `context.colors`, radii from `AppRadius`; strings in both ARB files; generated files
  are never edited; lints are not silenced; widgets never touch a repository; feature
  controllers never import each other (`DartAnalysisController`, which makes them, does).
- Repo text in English (`docs/PLAN.md` stays Russian, as it is).
- The work happens in a separate clone on the branch `quick-fixes`, made from `main`; commit there, one
  task at a time. The user's own checkout gets the finished change uncommitted. Never use `git stash`.
  A task ends with its tests passing and `flutter analyze` clean.
- Never hot reload or restart the user's running FAgent. Move files to the Trash, do not delete them.

## What the real server answers (Dart 3.14.2, checked on 2026-12-24)

- Without `codeActionLiteralSupport` it sends bare commands; with it, literals with `kind`, `title` and
  `edit` or `command`. With `experimental: {snippetTextEdit: true}` an edit can carry
  `insertTextFormat: 2`; its text is a snippet, already indented for its place.
- An edit is `edit.documentChanges`: entries with `textDocument.uri` and `edits`, or resource
  operations (`{kind: 'create', uri}`). `textDocument.version` can be `null`.
- Actions with an `edit` also have a `command` `dart.logAction`: telemetry, not needed.
- Kinds: `quickfix.…` (`quickfix.ignore.line`, `.file`, `.analysis` for "Ignore …"), `refactor.…`,
  `source.organizeImports`, `source.fixAll`, `source.sortMembers`. Fixes are offered from anywhere on
  the diagnostic's line. `context.only: ['quickfix']` leaves out the rest.
- The commands without an `edit`: `refactor.perform` with
  `[kind, path, version, offset, length, options]`, `kind` being `EXTRACT_METHOD`,
  `EXTRACT_LOCAL_VARIABLE`, `EXTRACT_WIDGET` or `INLINE_LOCAL_VARIABLE` (others exist), `options` `null`
  or `{name: …}`; `dart.edit.organizeImports`; `dart.edit.fixAll`.
- `workspace/executeCommand` answers `null`. Before that the server sends the request
  `workspace/applyEdit` (`params.edit`), or the notification `window/showMessage` (`params.message`)
  and no edit when the name or the code does not allow it.
- A widget may get a name the file already has; a variable or a method may not.

## Review Focus

- ⌘. on a selection made backwards or across a folded block: the range sent is in document lines, start
  before end. Pinned in Task 3.
- An agent writes the file on disk while the menu is open: the menu closes, nothing of the old answer is
  applied. Pinned in Task 3.
- A change made while a snippet is being filled in: the old snippet ends, the new one takes Tab. Pinned
  in Task 2.
- A file with Windows line breaks: the edit lands in the right place and the file keeps them. Pinned in
  Task 2.
- Settings or another tab opens while the menu is up: no menu stays above it. Pinned in Task 4.

---

### Task 1: The LSP client: code actions and commands

**Files:**
- Create: `lib/_core/dart_analysis/models/dart_code_action.dart`
- Modify: `lib/_core/dart_analysis/dart_analysis_server.dart`,
  `lib/code_view/data/dart_analysis_repository.dart`,
  `test/support/memory_dart_analysis_repository.dart`
- Test: `test/_core/dart_analysis/lsp_models_test.dart`,
  `test/_core/dart_analysis/dart_analysis_server_test.dart`,
  `test/code_view/dart_analysis_repository_test.dart`

**Interfaces (produces):**

```dart
/// One edit of an action; [isSnippet]: its text has places to fill in.
typedef DartActionEdit = ({LspTextEdit edit, bool isSnippet});

/// The groups of the menu, in their order.
enum DartActionGroup { fix, change, file }

/// What an action asks a name for.
enum DartExtraction { method, localVariable, widget }

final class DartWorkspaceEdit {
  static DartWorkspaceEdit? fromJson(Object? json); // null when malformed
  List<DartActionEdit>? editsOf(String path); // null when anything but [path] changes
}

final class DartCodeAction {
  static DartCodeAction? fromJson(Object? json); // null for what is never listed
  final String title;
  final DartActionGroup group;
  final bool isIgnore;
  final DartWorkspaceEdit? edit;
  final DartActionCommand? command; // null when there is an edit
  DartExtraction? get extraction;
}

final class DartActionCommand {
  final String name;
  final List<Object?> arguments;
  DartActionCommand named(String name); // options {name: …} in place of the last argument
}

/// [edit] when the server sent one, else [message], its reason.
typedef DartActionResult = ({DartWorkspaceEdit? edit, String? message});

// DartAnalysisServer
Future<List<DartCodeAction>> codeActions(String path, LspRange range, {bool fixesOnly = false});
Future<DartActionResult> perform(DartActionCommand command);

// IDartAnalysisRepository: empty without a server, null on an error or a timeout
Future<List<DartCodeAction>?> codeActions(String path, String text, LspRange range, {bool fixesOnly});
Future<DartActionResult?> perform(String path, String text, DartActionCommand command);
```

`MemoryDartAnalysisRepository` gains `onCodeActions` and `onPerform` in the style of its neighbours.

- [ ] **Step 1: Write the failing model tests.** `fromJson` gives `null` for "Sort Members", for a
  `refactor.perform` of another kind, for `dart.refactor.add_constructor_name`, and for an action whose
  edit is malformed. An action with an `edit` drops its `dart.logAction`. `editsOf` is `null` for an
  edit of `analysis_options.yaml`, for a `create` operation, and for two files; `insertTextFormat: 2`
  gives `isSnippet`. `named('PageBody')` keeps the first five arguments. Groups follow the kind.
- [ ] **Step 2: Write the failing server tests** with `ScriptedLspProcess`: the capabilities sent
  (`workspace.applyEdit`, `workspace.workspaceEdit.documentChanges`, `textDocument.codeAction` with
  literals, `experimental.snippetTextEdit`); `fixesOnly` sends `only: ['quickfix']`; `perform` returns
  the edit of `workspace/applyEdit` and answers `{applied: true}`; without an edit it returns the text of
  `window/showMessage`; a `workspace/applyEdit` while no command runs is answered `{applied: false}`; two
  `perform` at once run one after the other, each with its own edit; after an error answer the next one
  works.
- [ ] **Step 3: Write the failing repository tests:** the pending text is sent first; empty without a
  server; `null` on an error.
- [ ] **Step 4: Run them, see them fail, implement, see them pass.**
  `flutter test test/_core/dart_analysis test/code_view/dart_analysis_repository_test.dart`
- [ ] **Step 5: `flutter analyze`, commit** `feat(dart_analysis): code actions and their commands`

---

### Task 2: Applying a change

**Files:**
- Create: `lib/code_view/controller/action_edit.dart`
- Modify: `lib/code_view/controller/completion_edit.dart`,
  `lib/code_view/controller/dart_completion_controller.dart`
- Test: `test/code_view/action_edit_test.dart`, `test/code_view/dart_completion_controller_test.dart`

**Interfaces:**
- Consumes: `DartActionEdit` (Task 1), `applyTextEdits`, `Snippet.parse`, `SnippetSession`,
  `CodeDocument.changeAsApp`.
- Produces:

```dart
/// Applies [edits] as one undo step. Returns the snippet to fill in, null without places for Tab.
SnippetSession? applyActionEdits(CodeLineEditingController editing, List<DartActionEdit> edits);

// DartCompletionController: closes the list, ends the snippet being filled in, applies, and keeps the
// new snippet for Tab.
void applyEdits(List<DartActionEdit> edits);
```

The end of `applyCompletion` (start a session, or select `$0`) and `_after` become functions both files
use; `applyCompletion` behaves as before and its tests stay unchanged.

- [ ] **Step 1: Write the failing tests** of `applyActionEdits`, with texts of the real server:
  - `${1:widget}(${2:child}: Text('one'))` over `Text('one')`: `widget` is selected, a session with two
    stops is returned
  - `Padding($0\n            padding: …` : the caret is after `(`, nothing is returned, and no line gets
    more indentation than the server gave it
  - `stream: ${0:stream}`: `stream` is selected
  - an import inserted at 0:0 with the caret on line 11: the caret is on line 12 at the same column
  - two plain edits and a snippet edit below them: all three are right, one undo brings back the text
  - a plain edit with `$name` and `\n` in its text stays as it is
  - a file with `\r\n`: the place is right, and the text saved still has `\r\n`
  - a folded block above: unfolded, the place is right
- [ ] **Step 2: Write the failing tests** of `applyEdits`: Tab goes to the second stop; a snippet that was
  being filled in ends; the list closes; `document.appEdits` was set while the text changed.
- [ ] **Step 3: Run them, see them fail, implement, see them pass.**
  `flutter test test/code_view/action_edit_test.dart test/code_view/completion_edit_test.dart test/code_view/dart_completion_controller_test.dart`
- [ ] **Step 4: `flutter analyze`, commit** `feat(code_view): changes of the server with places to fill in`

---

### Task 3: What the menu does

**Files:**
- Create: `lib/code_view/controller/code_actions_controller.dart`
- Modify: `lib/code_view/controller/dart_analysis_controller.dart`
- Test: `test/code_view/code_actions_controller_test.dart`

**Interfaces:**
- Consumes: the repository methods of Task 1.
- Produces:

```dart
/// Why nothing opened or changed.
enum CodeActionsNotice { nothing, failed, otherFiles, starting, unavailable }

/// What a choice led to; everything empty: the menu waits for a name, or the choice was dropped.
typedef CodeActionsOutcome = ({
  List<DartActionEdit> edits,
  CodeActionsNotice? notice,
  String? message, // the server's reason when no name was asked for
});

final class CodeActionsController extends ChangeNotifier {
  CodeActionsController({required CodeDocument document, required IDartAnalysisRepository analysis});
  static const Duration searchingAfter = Duration(milliseconds: 300);

  bool get open;
  bool get searching;
  List<DartCodeAction> get rows; // after the filter, in the order of the groups
  int get highlighted;

  DartExtraction? get naming; // the menu is a field for a name
  String get suggestedName; // NewWidget, newMethod, value
  CodeNameError? get nameError;

  Future<CodeActionsNotice?> show();
  void filter(String query);
  void move(int step); // around the ends, as the completion list does
  Future<CodeActionsOutcome> choose([int? row]);
  Future<CodeActionsOutcome> submitName(String name);
  void dismiss();
}

/// The server's words, or a widget name the file has already.
typedef CodeNameError = ({String? message, String? taken});

// DartAnalysisController
CodeActionsController actionsFor(CodeDocument document); // the caller disposes it
```

Rules the signatures leave open:
- `show` sends the selection as a range (`index2lineIndex`, start before end), or the caret as an empty
  one. It lists actions whose edit names only this file (`editsOf(path) != null`) and all with a command.
- Order: `fix`, `change`, `file`; in `fix` those with `isIgnore` last; otherwise the server's order.
- The filter splits the query at spaces; a row stays when its title has every part, in any case.
- An empty answer is `starting` while the repository's `status` is idle or starting, and `unavailable`
  when it is that; only then is it `nothing`.
- `choose` on an extraction sets `naming` and returns an empty outcome. `submitName` trims; a widget name
  among the top-level names of `documentSymbols` is `taken`; the server's message becomes `nameError`
  and the menu stays. Any other choice closes the menu first and then performs.
- A command that answers with neither an edit nor a reason (imports already in order) gives `nothing`.
- The listener on `document.editing` closes the menu at any change of the text or the selection. An answer
  counts only while its token, `codeLines` and selection are the ones it was asked with.

- [ ] **Step 1: Write the failing tests**, one for each rule above, and: `searching` opens the menu after
  300 ms and not before; an answer without rows gives `nothing` and closes it, or
  `starting` or `unavailable` by the status; `null` gives `failed`; a
  second `show` drops the first; a reload of the file while the menu is open closes it and a late
  `choose` returns no edits; a command that answers with another file gives `otherFiles`; `dispose` while
  an answer is on its way.
- [ ] **Step 2: Run them, see them fail, implement, see them pass.**
  `flutter test test/code_view/code_actions_controller_test.dart`
- [ ] **Step 3: `flutter analyze`, commit** `feat(code_view): what the ⌘. menu offers and does`

---

### Task 4: The menu on ⌘.

**Files:**
- Create: `lib/code_view/widgets/code_actions_menu.dart`
- Modify: `lib/code_view/widgets/code_editor_view.dart`, `lib/_core/localization/intl_en.arb`,
  `lib/_core/localization/intl_ru.arb`
- Test: `test/code_view/code_actions_menu_test.dart`

**Interfaces:**
- Consumes: Task 2's `applyEdits`, Task 3's controller, `codeCaretPlace(...).listPosition`,
  `_showMessage`.
- Produces: `CodeActionsMenu({required controller, required onChoose, required onName, required onClose})`,
  `static double heightFor(CodeActionsController)`; `_CodeEditorViewState._openActions()` (Task 5's bulb
  calls it).

| String | English | Russian |
| --- | --- | --- |
| `codeActionsFilter` | Filter | Фильтр |
| `codeActionsFixes` | Fixes | Исправления |
| `codeActionsChange` | Change the code | Изменить код |
| `codeActionsFile` | Whole file | Весь файл |
| `codeActionsNothing` | Nothing to change here | Здесь нечего менять |
| `codeActionsNoMatch` | No matches | Ничего не найдено |
| `codeActionsOtherFiles` | This change also touches other files | Это изменение затрагивает и другие файлы |
| `codeActionsName` | Name | Имя |
| `codeActionsNameTaken` | {name} is already in this file | {name} уже есть в этом файле |

Existing strings are reused for "Searching…", "The search did not finish", "Read-only", "Analyzing…"
(`starting`) and "Dart analysis unavailable".

- The menu is a third overlay beside the list's, placed the same way, in a `CodeEditorTapRegion`: 360
  wide, a field on top, rows of 24, headings of 24, ten rows before it scrolls. The highlighted row stays
  in view.
- Its field has the focus while it is open, and the editor gets it back when it closes. It closes on Esc,
  a tap outside, a scroll of the code, and when the focus goes elsewhere in the app; `_onPrimaryFocus`
  shows how the window losing the focus is told apart.
- Opening it dismisses the completion list, the parameter hints and the hover card.
- `SingleActivator(LogicalKeyboardKey.period, meta: true)`. The engine gives a key without Latin letters
  its US meaning (`FlutterKeyboardManager.mm`, `buildLayout`), so the Russian `ю` key counts as the
  period.

- [ ] **Step 1: Write the failing widget tests**, a full `CodeEditorView` with
  `MemoryDartAnalysisRepository`: ⌘. shows the rows with three headings; typing `pad` leaves one row and
  Enter puts the server's text into the editor; ↑↓ skip the headings; a click on a row; Esc and a tap
  outside change nothing and typing then goes into the code; ⌘Z brings back the text at once; "Wrap with
  widget…", then Tab, types in the second place; "Extract Widget" shows a field with `NewWidget`
  selected, a server message and a taken name below it, and applies a good one; the notices at the bottom,
  each; `_message` in a read-only file; nothing in `pubspec.yaml`; Settings (the `Offstage` wrapper of
  `code_search_test.dart`) and another tab close it; it stays inside a small window.
- [ ] **Step 2: Run them, see them fail, implement, see them pass.**
  `flutter test test/code_view test/_core/localization`
- [ ] **Step 3: `flutter analyze`, commit** `feat(code_view): fixes and "Wrap with…" on ⌘.`

---

### Task 5: The light bulb

**Files:**
- Create: `lib/code_view/widgets/code_light_bulb.dart`
- Modify: `lib/code_view/controller/code_actions_controller.dart`,
  `lib/code_view/widgets/code_editor_view.dart`
- Test: `test/code_view/code_light_bulb_test.dart`, `test/code_view/code_actions_controller_test.dart`

**Interfaces:**
- Produces: `ValueListenable<int?> get bulb` on the controller (the document line, `null` for none) and
  `static const Duration bulbAfter = Duration(milliseconds: 300)`;
  `CodeLightBulb({required editing, required notifier, required bulb, required color, required onTap})`,
  18 wide, first in the gutter's row, only for tabs that have an actions controller.

- The controller listens to `document.editing` and `document.diagnostics`. An edit, a move to another line
  or new diagnostics clear the bulb and start the timer again. When it fires on a line that a diagnostic
  covers, it asks with `fixesOnly: true` at the caret. The bulb shows when a listed action is not
  `isIgnore`.
- The same text, line and diagnostics are not asked about twice.
- As built: a move along the line keeps the bulb and the answer on its way; the end of a server's first
  analysis (`analyzed`) starts the timer again, so the bulb comes back after the server slept.
- The bulb is painted from the notifier's paragraphs, like `CodeLineNumbers`, with the icon laid out once.
  A press on it calls `onTap` and does not select the line; elsewhere the column does nothing.

- [ ] **Step 1: Write the failing controller tests:** each rule above with `fakeAsync`; ten keystrokes 100
  ms apart ask once, after the last; a line without a diagnostic asks nothing; only "Ignore …": no bulb; an
  answer after the caret moved is dropped; nothing after `dispose`.
- [ ] **Step 2: Write the failing widget tests:** the bulb is beside its line, also when scrolled and below
  a folded block; a click opens the menu; the code does not move when it appears; no column in read-only
  files and `pubspec.yaml`; the click on a line number still selects the line.
- [ ] **Step 3: Run them, see them fail, implement, see them pass.** `flutter test test/code_view`
- [ ] **Step 4: `flutter analyze`, commit** `feat(code_view): a light bulb where there is a fix`

---

### Task 6: The real server, speed, documents, delivery

**Files:**
- Modify: `test/integration/dart_analysis_test.dart`, `README.md` (the list under "Code"),
  `docs/PLAN.md` (line 263)

- [ ] **Step 1: Test against the real server** (`DART_LSP_TEST=1`), through a `CodeActionsController` and
  `applyActionEdits` on a file that exists only in the editor, comparing the whole text after the change:
  "Wrap with Padding"; "Wrap with widget…" and its two places; an import for a class of the project;
  "Extract Widget" as `PageBody`, with the name `page body` (the server's reason, nothing changed) and
  with a taken name; "Extract Local Variable"; "Organize Imports"; no row that changes
  `analysis_options.yaml`. The project of these tests has to resolve `package:flutter`; without network
  (`flutter pub get --offline`).
- [ ] **Step 2: Measure** in a separate profile build with its own data folder and bundle id, never with
  `build/` copied from the clone: the caret moved with ↓ through 300 lines of a 5,000-line file with 200
  diagnostics, then stopping 30 times for 500 ms, and the menu opened and filtered 20 times. Three runs
  each, in turns with the base for the first two. Frames over 8.3 ms, and how often the server was asked.
  The numbers go into the commit message.
- [ ] **Step 3:** Update `README.md` and `docs/PLAN.md`.
- [ ] **Step 4:** `flutter analyze`, the full `flutter test` and the opt-in server tests pass. Commit
  `docs: quick fixes`.
- [ ] **Step 5:** After the whole-branch review: check that nothing in the user's checkout overlaps, apply
  the change there uncommitted, run `flutter pub get`, `flutter analyze` and
  `flutter test test/code_view test/_core/dart_analysis test/_core/localization` there, and tell the user
  it is ready. Ask them to press ⌘. in the running app with the English and the Russian layout. Do not
  restart their app.
