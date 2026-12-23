# Typing Help Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While the user types, the editor offers Flutter snippets and the user's own ones, shows the
parameters of a call, and completes packages and versions in `pubspec.yaml`.

**Architecture:** A new feature `lib/snippets/` reads the built-in set and the user's file and gives
one list. `DartCompletionController` merges it into the server's answer with a pure function.
Parameter hints are a second controller per tab. The LSP client learns signatures, `pubspec.yaml` and
decoding large messages in another isolate.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, `control`, freezed, gen-l10n, `re_editor` (our fork),
`dart language-server`. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-22-typing-help-design.md`

## Global Constraints

- Snippets are offered from the second character of the word; without the server's answer they are
  shown alone after 300 ms; edits wait 50 ms before a request.
- The built-in set is 104 snippets. Its sources are the two MIT extensions; their notices ship with it.
- User's file: `snippets/dart.json` in the application support folder.
- Messages over 256 KB are decoded in another isolate; all messages keep their order.
- At most 1 ms per keystroke to build the list with 104 + 500 snippets; no late frames.
- Colors only from `context.colors`, radii from `AppRadius`; strings in both ARB files; generated
  files are never edited; lints are not silenced; widgets never touch a repository.
- Repo text in English (`docs/PLAN.md` stays Russian, as it is).
- The work happens in a separate clone on the branch `typing-help`; commit there, one task at a time.
  The user's own checkout gets the finished change uncommitted. Never touch that checkout, never use
  `git stash`. A task ends with its tests passing and `flutter analyze` clean.
- Never hot reload or restart the user's running FAgent. Move files to the Trash, do not delete them.

## Review Focus

- Esc closes a list of snippets while the server's answer is on its way: the answer must not open it
  again. Pinned in Task 5.
- Enter at the end of a line whose last word happens to begin a snippet name (`// row`, `'stack`,
  `list.wrap`): a new line, no snippet. Pinned in Task 5.
- A user's file that is broken for a moment (an editor saving in two steps) must not lose the
  snippets already loaded. Pinned in Task 3.
- Undo after inserting a snippet with a transform or a choice gives back the typed text, with nothing
  half replaced. Pinned in Task 2.
- The editor scrolled while the parameter card is open: the card stays at its line and is gone when
  the line is out of view. Pinned in Task 6.

---

### Task 1: The LSP client: signatures, YAML, large answers

**Files:**
- Create: `lib/_core/dart_analysis/analyzed_files.dart`,
  `lib/_core/dart_analysis/models/dart_signature.dart`
- Modify: `lib/_core/dart_analysis/lsp_connection.dart`,
  `lib/_core/dart_analysis/dart_analysis_server.dart`,
  `lib/code_view/data/dart_analysis_repository.dart`,
  `lib/code_view/controller/dart_completion_controller.dart` (the new return type only),
  `test/support/memory_dart_analysis_repository.dart`
- Test: `test/_core/dart_analysis/lsp_connection_test.dart`, `dart_analysis_server_test.dart`,
  `lsp_models_test.dart`, `analyzed_files_test.dart`, `test/code_view/dart_analysis_repository_test.dart`

**Interfaces:**
- Produces:
  - `bool isDartFile(String path)`; `bool isPubspec(String path)` (the file name is `pubspec.yaml`, in
    any folder); `bool isAnalyzedFile(String path)` (either); `String lspLanguageOf(String path)`
    (`dart` or `yaml`)
  - `final class DartSignature { String label; List<(int, int)> parameters; int? active; String? documentation; static DartSignature? fromJson(Object? json); }`:
    `parameters` are ranges in `label`, `active` is `null` when the server's index has no parameter,
    `documentation` is the first paragraph
  - `typedef DartCompletionAnswer = ({List<DartCompletion> items, bool incomplete});`
  - `Future<DartCompletionAnswer> IDartAnalysisRepository.complete(String path, String text, LspPosition position)`
  - `Future<DartSignature?> IDartAnalysisRepository.signature(String path, String text, LspPosition position)`
  - `LspConnection.isolateOver = 256 * 1024` (bytes)
- `open` of the repository takes every `isAnalyzedFile`; everything else keeps its `.dart` check.

- [x] **Step 1: Failing tests of the connection.** `a message over 256 KB between two small ones
  arrives whole and in order` (a notification, a response of 300 KB, a notification: the events come
  in this order and the response equals what was sent); `small messages are still handled in the same
  turn when nothing large is waiting`; `closing while a large message is decoded fails its request
  with LspClosedException and nothing is thrown later`; `a large message that is not JSON is skipped
  and the next one arrives`.
- [x] **Step 2: Implement.** `_onBytes` hands every frame's bytes to one queue; a frame over
  `isolateOver` is decoded with `Isolate.run`, and frames behind it wait.
- [x] **Step 3: Failing tests of the server and the models.** `initialize` declares
  `textDocument.signatureHelp`; `open` sends `languageId: yaml` for `/p/pubspec.yaml` and `dart` for
  `/p/lib/a.dart`; `isIncomplete: true` becomes `incomplete`, a plain array is complete. From
  `{"activeParameter": 1, "signatures": [{"label": "g(int first, [int second = 2])", "documentation":
  "Docs of g.\n\nMore.", "parameters": [{"label": "int first"}, {"label": "int second = 2"}]}]}`:
  the active range's text is `int second = 2`, the documentation is `Docs of g.`; `activeParameter: 2`
  gives `active == null`; a parameter label given as `[2, 11]` is the range itself; two parameters
  with the same text get two different ranges; `null` and an empty list give `null`.
- [x] **Step 4: Implement** the capability, `signatureHelp`, the language and the flag.
- [x] **Step 5: Failing tests of the repository, then implement.** `an open pubspec.yaml starts the
  server`, in a subfolder too; `another YAML file starts nothing`; `signature sends the unsent text
  first` and is `null` without a server.
- [x] **Step 6:** `flutter test test/_core/dart_analysis test/code_view` and `flutter analyze` pass.
  Commit `feat(code_view): signatures, pubspec.yaml and large answers in the LSP client`.

### Task 2: The snippet language and its session

**Files:**
- Modify: `lib/code_view/models/snippet.dart`, `lib/code_view/controller/snippet_session.dart`,
  `lib/code_view/controller/completion_edit.dart`
- Create: `lib/code_view/models/snippet_transform.dart`, `lib/code_view/models/snippet_variables.dart`
- Test: `test/code_view/snippet_test.dart`, `snippet_transform_test.dart`, `completion_edit_test.dart`

**Interfaces:**
- Produces:
  - `Snippet.parse(String body, {Map<String, String> variables = const {}})`
  - `Map<String, String> snippetVariables(String path, DateTime now)` with `TM_FILENAME`,
    `TM_FILENAME_BASE`, `TM_DIRECTORY`, `CURRENT_YEAR`, `CURRENT_MONTH`, `CURRENT_DATE` (two digits)
  - `SnippetStop.choices` (`List<String>`, empty without a choice); `SnippetStop.offsets` stays
  - `final class SnippetTransform { String apply(String text); }`
  - `SnippetSession.choices` (of the active stop), `SnippetSession.activeText`,
    `void SnippetSession.choose(String option)` (replaces the active stop's text and its mirrors,
    stays on the stop)
  - `applyCompletion(..., {Map<String, String> variables = const {}})`

- [x] **Step 1: Failing parser tests**, body → text and stops:
  - `class ${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/} {}` in `user_card.dart` → `class UserCard {}`
  - `${1:${TM_FILENAME_BASE/(.)(.*)/${1:/upcase}${2:/camelcase}/}}` in `user_card.dart` → `UserCard`,
    selected as stop 1
  - `const $1(); // ${1:Name}` → `const Name(); // Name`, one stop with two ranges
  - `${2:${1:Foo}State}` → `FooState`, stop 1 inside stop 2
  - `A.${1|min,max|}` → `A.min`, choices `[min, max]`; `${1|a\,b,c|}` → choices `[a,b` and `c]`
  - `${UNKNOWN:x}` → `x`; `$UNKNOWN` → nothing; `${TM_FILENAME/(/x/}` (a broken expression) → the
    file name
  - `${1:$1}` → empty, without an endless loop
  - `/upcase`, `/downcase`, `/capitalize`, `/camelcase`, `/pascalcase`; `$1`, `${1:+yes}`,
    `${1:-no}`, `${1:?yes:no}`; the options `g` and `i`
  - `\$`, `\}`, `\\` as before; every existing test stays green
- [x] **Step 2: Implement** as a small tree (text, stop, variable), then render it: the first stop of
  an index that has text gives it to the others.
- [x] **Step 3: Failing session tests.**
  - `a mirror with a transform changes when Tab leaves the stop`: `${1:foo} ${1/(.*)/${1:/upcase}/}`,
    type `bar`: `bar FOO`, after Tab `bar BAR`
  - the caret goes to the range without a transform, even when it comes second
  - `typing in stop 1 inside stop 2 grows stop 2`, and Tab then selects all of `BarState`
  - `typing over stop 2 drops the stop inside it and Tab goes on to $0`
  - `$1$2` side by side: typing in stop 1 does not grow stop 2
  - `choose replaces the text and its mirrors and stays on the stop`
  - `undo after Tab updated a transform, and undo after choose, give whole earlier texts`
- [x] **Step 4: Implement.** A range knows the range it was written in, so nested ranges and ranges
  that only touch are told apart. The active stop wins when two ranges hold the edit.
- [x] **Step 5:** `flutter test test/code_view` and `flutter analyze` pass. Commit
  `feat(code_view): variables, transforms, choices and nested stops in snippets`.

### Task 3: The snippets repository and the user's file

**Files:**
- Create: `lib/snippets/models/snippet_template.dart`, `lib/snippets/models/snippet_library.dart`,
  `lib/snippets/models/snippet_file_reader.dart`, `lib/snippets/data/snippets_repository.dart`,
  `assets/snippets/dart.json` (three snippets for now: `scaffold`, `col`, `initS`)
- Modify: `pubspec.yaml` (the asset folder), `lib/initialization/models/dependencies.dart`,
  `lib/initialization/data/initialize_dependencies.dart` (a step and its closer)
- Test: `test/snippets/snippet_file_reader_test.dart`, `snippet_library_test.dart`,
  `snippets_repository_test.dart`, the initialization tests

**Interfaces:**
- Produces:
  - `final class SnippetTemplate { List<String> prefixes; String description; String body; }`
  - `List<SnippetTemplate> readSnippetFile(String text)`; throws
    `SnippetFileException(int line, SnippetFileProblem problem)`,
    `enum SnippetFileProblem { missingComma, unexpectedEnd, syntax }`
  - `sealed class UserSnippets`: `UserSnippets$Missing`, `UserSnippets$Loaded(int count)`,
    `UserSnippets$Broken(int line, SnippetFileProblem problem)`
  - `final class SnippetLibrary { List<SnippetTemplate> builtin; List<SnippetTemplate> user; UserSnippets file; SnippetIndex index({required bool builtin}); }`
  - `final class SnippetIndex { ({int start, List<SnippetMatch> matches})? matchesBefore(String before); }`,
    `typedef SnippetMatch = ({SnippetTemplate template, String prefix, bool user})`
  - `abstract interface class ISnippetsRepository { ValueListenable<SnippetLibrary> get library; Future<void> load(); Future<void> openUserFile(); Future<void> dispose(); }`,
    `SnippetsRepositoryImpl({required AssetBundle bundle, required String folder, ProcessRunner runProcess})`
  - `Dependencies.snippetsRepository`

- [x] **Step 1: Failing reader tests.** Line and block comments and trailing commas are allowed, and
  `//` inside a string stays; `prefix` as a text or a list, `body` as a text or lines joined with
  `\n`; one level of nesting (a group of snippets) is read, as VS Code does; an entry without
  `prefix` or `body`, or with a `scope` that names neither `dart` nor `flutter`, is skipped; an empty
  file and a file of comments give no snippets. A missing comma after line 14 gives
  `(14, missingComma)`; a file cut in the middle `unexpectedEnd` with its last line; `{]` `syntax`.
- [x] **Step 2: Implement:** blank comments and trailing commas with spaces of the same length, then
  `jsonDecode`; the offset of its `FormatException` gives the line.
- [x] **Step 3: Failing tests of the library.** `matchesBefore`:
  - `  sta` with `stack` → start 2; `STA` too; one letter → `null`; `mysta` → `null`
  - `@mac` with `@macro` → start 0; `doc-im` with `doc-image` → the whole `doc-im` is the word
  - a name that begins with a symbol only when nothing but spaces is before it: `a ==` → `null`
  - one match per template, with the short name that is equal to the word, else the first that fits
  - a user's `stl` hides that name of a built-in template, whose `fstless` still matches; a built-in
    template without names left is gone; `builtin: false` leaves the user's
- [x] **Step 4: Implement**, names grouped by their first character, the index built once per change.
- [x] **Step 5: Failing repository tests** in a temporary folder: `load` twice reads once; without a
  file the state is `Missing`; `openUserFile` creates the folder and the file with one commented
  example (the reader accepts it, 0 snippets) and runs `open <path>`, then `open -t <path>` when that
  fails; an existing file is never overwritten; saving the file, replacing it by a rename, breaking
  it (`Broken`, the last good snippets stay), repairing it and deleting it (`Missing`, none left)
  each arrive within 2 s; the folder deleted and created again by `openUserFile` is watched again;
  after `dispose` no change arrives and no watcher runs.
- [x] **Step 6: Implement.** Watch the folder, not the file; read 200 ms after the last event. A
  failure to read or watch is logged and leaves the built-in set working.
- [x] **Step 7:** Add the initialization step (nothing is read until `load`) and its closer. Tests
  and `flutter analyze` pass. Commit `feat(snippets): the snippets repository and the user's file`.

### Task 4: The built-in set

**Files:**
- Modify: `assets/snippets/dart.json`
- Create: `assets/snippets/LICENSE-flutter-snippets.txt`, `assets/snippets/LICENSE-flutter-plus.txt`
  (the two `LICENSE.txt`, unchanged), `test/snippets/builtin_snippets_test.dart`,
  `test/integration/builtin_snippets_test.dart`

**Interfaces:**
- Consumes: `readSnippetFile`, `Snippet.parse`, `snippetVariables`.
- Sources, already on this machine, read only:
  `~/.vscode/extensions/alexisvt.flutter-snippets-3.0.0/snippets/dart.json` and
  `~/.vscode/extensions/plugfox.flutter-plus-0.7.2/snippets/{dart,flutter}.json`.

- [x] **Step 1: Failing test** `test/snippets/builtin_snippets_test.dart`: exactly 104 snippets; no
  short name twice (case counts); every short name of a kept snippet is there (write all of them out
  in the test, from the two sources without the dropped ones); none of the dropped ones: `fblocprov`,
  `main`, `try`, `test`, `unitTest`, `doc-disabled`, `@doc-disabled`, `wrapWithBuilder`, `timeout`;
  none of the server's: `stful`, `stless`, `stanim`, `class`, `fun`, `for`, `forin`, `if`, `ife`,
  `do`, `while`, `switch`, `group`; the seven pairs of the spec are one snippet each; every snippet
  has a description and a body that parses with no `Key? key`, `@required` or `Container()` in it.
- [x] **Step 2: Write the set** by the rules in the spec's "The built-in set". Start descriptions
  with what is inserted ("Column with children"), in English, at most 60 characters. Keep the choices
  of Flutter Plus and add none, except the import choice of `mateapp`, `cupeapp` and `fimpmat`
  (`package:flutter/material.dart` first, then `package:material_ui/material_ui.dart`; for Cupertino
  the same with `cupertino_ui`).
- [x] **Step 3: The real-server test**, opt-in like `test/integration/dart_analysis_test.dart`
  (`DART_LSP_TEST=1`): a temporary Flutter project; each snippet goes into a file of its own in the
  place it belongs to (top of the file, member, statement, expression), with the names it needs
  declared around it. No error, and no deprecation except the import. All files are opened with one
  server, so the run stays under a minute.
- [x] **Step 4:** Run both; fix the set until both pass. Commit
  `feat(snippets): 104 Flutter snippets from Flutter Snippets and Flutter Plus`.

### Task 5: Snippets and choices in the completion list

**Files:**
- Create: `lib/code_view/controller/completion_merge.dart`
- Modify: `lib/code_view/controller/dart_completion_controller.dart`,
  `lib/code_view/controller/dart_analysis_controller.dart`,
  `lib/code_view/controller/code_workspace.dart`, `lib/app_settings/models/app_settings.dart`,
  `lib/workspace/widgets/workspace_config_widget.dart`,
  `lib/initialization/data/initialize_dependencies.dart`
- Test: `test/code_view/completion_merge_test.dart`, `dart_completion_controller_test.dart`,
  `code_completion_test.dart`, `test/app_settings/app_settings_test.dart`,
  `test/support/memory_snippets_repository.dart`

**Interfaces:**
- Consumes: `SnippetIndex.matchesBefore`, `SnippetSession.choices`/`choose`, `snippetVariables`,
  `DartCompletionAnswer`.
- Produces:
  - `List<DartCompletion> mergeCompletions({required String before, required int line, required List<DartCompletion> server, required SnippetIndex? snippets})`:
    `before` is the caret's line up to the caret, `line` its document line; no Flutter import, so it
    can be measured alone. A snippet's row has kind `snippet`, the matched name as its label, the
    description as its detail and an edit from the word's start to the caret.
  - `bool insideStringOrComment(String before)`
  - `AppSettings.flutterSnippets` (`true` by default; `copyWith`, JSON, `==`, `hashCode`)
  - `CodeViewRegistry(snippets: ISnippetsRepository?)` and `bool Function() builtinSnippets` beside
    `formatOnSave`; `DartCompletionController(document:, analysis:, snippets:, builtinSnippets:)`

- [x] **Step 1: Failing table test of the merge.** One row per case, expected labels in order:
  - `row` with server `Row`, `rowCount` → `row` (snippet), `Row`, `rowCount`
  - `stack` with a variable `stack` and the class `Stack` → the variable, `Stack`, the snippet
  - `sta` with server `Stack`, `instance` → `Stack`, the snippets that start with it, `instance`
  - a user's `stful` with the server's snippet `stful` → the user's only; a user's `if` with the
    keyword `if` → the user's first (keywords and the server's snippets do not count as names)
  - none for `list.wrap`, `'row`, `"a row`, `// row`, `/// row`, `/* row`, `r`; offered in
    `'${row` and after `'a' + row`
  - `@mac` and `doc-im` → the snippet, its edit starts at the word's start
  - `snippets: null` gives the order of today
- [x] **Step 2: Implement** the two functions.
- [x] **Step 3: Failing controller tests** (fake analysis whose answer the test completes):
  - an answer after 100 ms: one list; no answer: the snippets after 300 ms, then the full list
  - a server that sleeps: the snippets at once; when the status becomes ready and the list is still
    open, `complete` is asked once more and the list is filled up; not when it was closed meanwhile
  - the row the user moved to stays highlighted when the answer comes, also at another index; without
    a move the first row is highlighted
  - Esc while the answer is on its way: the list stays closed
  - `doc-` and `@m` ask the server nothing
  - Enter on `row` in `user_card.dart` inserts the snippet; undo gives `row` back
  - a stop with choices opens the list with all options, the current one highlighted; ↓ Enter puts the
    next one in and closes the list; Tab goes to the next stop; typing `ce` leaves `center`; typing
    `x` shows no options and typing goes on as usual; the server is not asked while options are shown
  - turning the setting off takes effect at the next letter; the user's snippets stay
- [x] **Step 4: Implement.** The first Dart tab calls `load()`. Remove the status listener in
  `dispose`.
- [x] **Step 5: Widget tests** in `code_completion_test.dart`: the row shows name and description;
  Enter after `// row` and after `'stack` makes a new line; a read-only Dart file has no list.
- [x] **Step 6:** Point `codeViews.builtinSnippets` at the setting beside `formatOnSave`. All tests of
  `test/code_view test/app_settings test/workspace` and `flutter analyze` pass. Commit
  `feat(code_view): snippets and choices in the completion list`.

### Task 6: Parameter hints

**Files:**
- Create: `lib/code_view/controller/code_signature_controller.dart`,
  `lib/code_view/widgets/code_signature_card.dart`
- Modify: `lib/code_view/controller/dart_analysis_controller.dart`,
  `lib/code_view/widgets/code_editor_view.dart`,
  `lib/workspace/widgets/shortcuts_settings_section.dart` (⇧⌘Space), both ARB files
- Test: `test/code_view/code_signature_controller_test.dart`, `code_signature_test.dart`

**Interfaces:**
- Consumes: `IDartAnalysisRepository.signature`, `DartSignature`.
- Produces: `CodeSignatureController({required CodeDocument document, required IDartAnalysisRepository analysis})`
  (`ChangeNotifier`): `DartSignature? signature`, `void trigger()`, `void dismiss()`;
  `DartAnalysisController.signatureFor(CodeDocument document)`

- [x] **Step 1: Failing controller tests.** An edit that leaves `(` or `,` before the caret asks after
  50 ms; a letter with no card open asks nothing; with the card open every edit and caret move asks
  again; `null` closes it; an answer older than the last edit or move is dropped; `trigger` asks at
  once; `dismiss` closes it and drops the answer on its way; a selection closes it; a nested call shows
  the inner one and, after `)`, the outer one; the line sent counts folded lines; nothing is asked
  after `dispose`.
- [x] **Step 2: Implement.**
- [x] **Step 3: Failing widget tests.** The card is above the line and the list below it; on the first
  line the card is below, and hidden while the list is open; the active parameter is bold and no other
  text; none is bold with `active == null`; a label longer than the card wraps; Esc closes the list,
  then the card, then the snippet; a click outside and another tab close it; ⇧⌘Space opens it;
  scrolling moves it with its line and hides it when the line is out of view; light, dark, `en`, `ru`,
  900×600 without overflow.
- [x] **Step 4: Implement.** The card looks like `CodeHoverCard` (same width limit, surface, border,
  radius). Take the caret's position out of `_listPosition` and use it for both. Not for read-only
  files and not for `pubspec.yaml`.
- [x] **Step 5:** `flutter test test/code_view test/workspace` and `flutter analyze` pass. Commit
  `feat(code_view): parameter hints`.

### Task 7: pubspec.yaml

**Files:**
- Modify: `lib/code_view/controller/dart_completion_controller.dart`,
  `lib/code_view/widgets/code_editor_view.dart:159`, `lib/code_view/widgets/code_view.dart:303`
- Test: `test/code_view/pubspec_completion_test.dart`, `code_workspace_sleep_test.dart`,
  `code_diagnostics_test.dart`, `test/integration/dart_analysis_test.dart`

**Interfaces:**
- Consumes: `isPubspec`, `isAnalyzedFile`, `DartCompletionAnswer.incomplete`.

- [x] **Step 1: Failing controller tests** for `/p/pubspec.yaml`:
  - `f` asks nothing, `fl` asks once, `flu` and `flut` ask nothing and narrow the list; an answer that
    comes after `flu` was typed is still used; back to `f` closes the list; `fl` → `fo` asks again;
    an incomplete answer is asked for again at every pause
  - choosing `drift: ` inserts it and asks for the version at once; typing `drift: ` by hand too
  - an empty answer for a version is asked for once more after 3 s; not when the caret moved, and not
    a third time
  - `^2.` keeps `^2.36.0` in the list; Enter replaces the whole `^2.`
  - no snippets and no parameter hints
- [x] **Step 2: Implement.** In YAML the word is `[A-Za-z0-9_^.+-]`. Dart files keep asking after
  every pause.
- [x] **Step 3: Failing tests around it, then implement:** an error in `pubspec.yaml` is underlined
  and the footer is shown; ⇧⌥F and saving leave the file as it is; with only `pubspec.yaml` open the
  server starts in Code and not in Chat; an unsaved `pubspec.yaml` does not keep the server awake.
- [x] **Step 4:** Real server (`DART_LSP_TEST=1`): names for `flu`, the version of `path: ` within
  two requests, the parameters of a call.
- [x] **Step 5:** `flutter test test/code_view` and `flutter analyze` pass. Commit
  `feat(code_view): packages and versions complete in pubspec.yaml`.

### Task 8: Settings, licences, measurements, documents

**Files:**
- Create: `lib/snippets/controller/snippets_controller.dart`,
  `lib/snippets/widgets/snippets_config_widget.dart`,
  `lib/snippets/widgets/snippets_settings_rows.dart`,
  `lib/app_settings/widgets/licenses_dialog.dart`
- Modify: `lib/app_settings/widgets/general_settings_section.dart`, both ARB files,
  `lib/initialization/data/initialize_dependencies.dart` (registers the notices), `README.md`,
  `docs/PLAN.md` (stage 2 ticked under "Вид «Код»")
- Test: `test/snippets/snippets_controller_test.dart`, `snippets_settings_rows_test.dart`,
  `test/app_settings/licenses_dialog_test.dart`

**Interfaces:**
- Consumes: `ISnippetsRepository`, `AppSettings.flutterSnippets`.
- Produces: `SnippetsController` (`DroppableControllerHandler`; freezed state with the `UserSnippets`
  and whether opening failed), `void openUserFile()`; `LicensesDialog.show(BuildContext context)`

- [x] **Step 1: Failing tests, then implement the rows** below "Format on save": **Flutter snippets**
  (switch), **My snippets** (the state and **Open**), **Open-source licences** (**Open**). States:
  "None yet", "12 snippets" (plural forms in both languages), "Line 14: a comma is missing", "Line 20:
  the file ends too early", "Line 3: this is not valid JSON", and an error when the file could not be
  opened. A change of the file shows without reopening Settings. Settings alone loads the snippets.
- [x] **Step 2: Failing tests, then implement the licences:** `LicenseRegistry` gives both notices
  under "Flutter Snippets" and "Flutter Plus"; the dialog shows Flutter's `LicensePage` (a dialog, so
  its back button is not under the window buttons), closes with Esc, and is right in light, dark,
  `en`, `ru` and 900×600.
- [x] **Step 3: Measure** and write the numbers into the commit message:
  - `mergeCompletions` for `co` with 104 + 500 snippets and 400 server entries, compiled with
    `dart compile exe`: at most 1 ms
  - reading, sorting and narrowing the answer for `fl` on the UI isolate: at most 4 ms; when it is
    more, move sorting and parsing into the isolate that decodes
  - a separate profile build with its own data folder: 80 keystrokes in 5,000 lines within 6 s of CPU
    and a package name typed in `pubspec.yaml`, both without a late frame
- [x] **Step 4:** Update `README.md` and `docs/PLAN.md`.
- [x] **Step 5:** `flutter analyze`, the full `flutter test` and both opt-in server tests pass. Commit
  `feat(snippets): settings, licences and documents`.
- [x] **Step 6:** After the whole-branch review: apply the change to the user's checkout uncommitted
  (check first that nothing there overlaps), run `flutter pub get`, `flutter analyze` and
  `flutter test test/code_view test/snippets test/app_settings test/workspace` there, and tell the
  user it is ready. Do not restart their app.
