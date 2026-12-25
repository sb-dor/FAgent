# Rename and Closing Labels Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** F2 renames a Dart name in the whole project, with a list to confirm when more than the open
file changes and one ⌘Z for all of it; gray labels show what a closing bracket closes.

**Architecture:** The LSP client learns rename, import corrections, overridden members and closing
labels. `ProjectChanges` (one per project, owned by `CodeWorkspace`) writes a change of several files
all or nothing, and undoes and redoes it with the same code. `CodeRenameController` (one per document,
free of widgets) holds the field and the search; `RenamePlanner` checks the server's edits and makes the
change. The labels are painted over the editor from the lines it has laid out.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, gen-l10n, `re_editor` (our fork, unchanged),
`dart language-server`. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-24-rename-and-closing-labels-design.md`

## Global Constraints

- Dart files of the project only. Read-only Dart files: F2 says "Read-only". `pubspec.yaml` and all other
  files behave exactly as today.
- Nothing outside the project's folder is ever written. No file is ever renamed onto an existing one.
- A change of several files is all or nothing: every file is checked before the first is written, and a
  failed write puts back what was written.
- Files that are not open keep every line break they have; an open one is saved as always.
- A rename never formats. It works on the text of this moment: an answer that comes after an edit, or
  when the code is not shown any more, is dropped.
- Waiting: "Searching…" after 300 ms, "The search did not finish" after 60 s. The message with "Undo"
  stays 10 s. The last 10 renames of a project can be undone.
- Labels are never part of the text and never make the code scroll further.
- No more late frames than before when a 5,000-line file with 500 labels is scrolled or typed in.
- Colors only from `context.colors`, radii from `AppRadius`; strings in both ARB files; generated files
  are never edited; lints are not silenced; widgets never touch a repository; feature controllers never
  import each other (`DartAnalysisController` and `CodeWorkspace`, which make them, do); no `on Object`,
  untyped `catch` or `finally` in `*_controller.dart` (`test/_core/controller/controller_rules_test.dart`).
- Repo text in English (`docs/PLAN.md` stays Russian, as it is).
- The work happens in a separate clone on the branch `rename-and-labels`, made from `main` at `1377e91`
  or later (the fix of the undo steps is needed); commit there, one task at a time. The user's own
  checkout gets the finished change uncommitted. Never use `git stash`. A task ends with its tests
  passing and `flutter analyze` clean.
- Never hot reload or restart the user's running FAgent. Move files to the Trash, do not delete them.

## What the real server answers (Dart 3.14.2, checked on 2026-12-24)

- `textDocument/prepareRename` → `{range, placeholder}`; `null` where there is no name; for a name from
  Flutter or the SDK the error `-32010` with a message. `placeholder` is `''` on the declaration of a
  constructor without a name; where such a constructor is called it is the class.
- `textDocument/rename` with `newName` → `documentChanges`: entries with `textDocument.uri` and `edits`.
  A name that cannot be used is the error `-32010` with a message. Code it cannot read: `null`.
- With `workspace.workspaceEdit.resourceOperations: ['rename']` in the capabilities and
  `{renameFilesWithClasses: 'always'}` as the answer to `workspace/configuration`, the last entry can be
  `{kind: 'rename', oldUri, newUri}`: when the file is named after the class. It is sent even when a file
  of the new name exists.
- `workspace/willRenameFiles` with `{files: [{oldUri, newUri}]}` → edits of imports and `part of` in other
  files. An edit replaces the whole quoted uri. Its places never meet those of the rename.
- The text an edit replaces is not always the old name: `_repo` also changes `repo`, `Page` also
  `_PageState`, a constructor `.named`; a pattern `:final title` gets `title` inserted at an empty range.
- `dart/textDocument/super` → `{uri, range}` of the member overridden (for a class its superclass) or
  `null`. It answers for files that are not open too.
- With `initializationOptions: {closingLabels: true}` the notification
  `dart/textDocument/publishClosingLabels` brings `{uri, labels: [{label, range}]}` for open files of the
  project, about 7 ms after a change was sent. The bracket is on the line of `range.end`.
- The app sends a change 300 ms after the last edit, each file by itself: before a rename the text of
  every open file has to be sent, not only that of the file with the caret.
- Asked up to 50 ms after files that are not open changed on disk, it answers without them; from 100 ms
  on the answer was complete.
- Labels come again after every change, also when they stay the same. They follow the order of the closing
  brackets, not the text of their lines.
- `willRenameFiles` answers although the app does not announce `fileOperations`; without anything to
  correct the answer has no edits.
- With an overriding method it also renames the calls of the member above: `super.dispose()` becomes
  `super.close()`, also when that is Flutter's. The code then has an error.

## Review Focus

- An agent writes one of the files while the list is shown: nothing is changed, the user reads why. Task 2
  and Task 3.
- F2 right after typing in another tab: the server has the newest text of both files. Task 1.
- The renamed file is open, scrolled, and one of several tabs: tab, caret and scroll stay. Task 2.
- ⌘Z when the rename is not the last step of this file: only the typing goes; the next ⌘Z takes back the
  rename everywhere. Task 4.
- The window or the tab changes while the server searches 15 s for `dispose`: no list opens over another
  page. Task 4.

---

### Task 1: The LSP client: rename, overridden members, closing labels

**Files:**
- Create: `lib/_core/dart_analysis/models/dart_rename.dart`, `lib/_core/dart_analysis/models/dart_closing_label.dart`
- Modify: `lib/_core/dart_analysis/dart_analysis_server.dart`, `lib/code_view/data/dart_analysis_repository.dart`, `test/support/memory_dart_analysis_repository.dart`
- Test: `test/_core/dart_analysis/lsp_models_test.dart`, `test/_core/dart_analysis/dart_analysis_server_test.dart`, `test/code_view/dart_analysis_repository_test.dart`

**Interfaces:**
- Produces:

```dart
/// The name that can be changed; `name` is empty for a constructor without one.
typedef DartRenameTarget = ({LspRange range, String name});

/// Either is `null`: no name there, or no reason given.
typedef DartRenameStart = ({DartRenameTarget? target, String? message});
typedef DartRenameAnswer = ({DartProjectEdit? edit, String? message});

/// Edits by absolute path, and the file that gets another name.
final class DartProjectEdit {
  const DartProjectEdit(this.files, {this.fileRename});
  /// `null` for `null`, a malformed entry, a uri that is no file, a path listed twice, more than one
  /// file operation, or one other than `rename`.
  static DartProjectEdit? fromJson(Object? json);
  final Map<String, List<LspTextEdit>> files;
  final ({String from, String to})? fileRename;
}

/// `line` is the document line of the closing bracket.
typedef DartClosingLabel = ({String label, int line});
final class DartFileLabels { final String path; final List<DartClosingLabel> labels; }

// IDartAnalysisRepository; without a server the "empty" value, `null` on an error or a timeout
Future<DartRenameStart?> prepareRename(String path, String text, LspPosition position);
Future<DartRenameAnswer?> rename(String path, String text, LspPosition position, String newName);
/// The imports to correct when `from` becomes `to`.
Future<DartProjectEdit?> importsFor({required String from, required String to});
/// The member the one declared at `position` of `path` overrides; `path` need not be open.
Future<LspLocation?> overridden(String path, LspPosition position);
Stream<DartFileLabels> get labels;
```

- [ ] **Step 1: Write the failing tests.** Models: each form of the answers above parses; a `create`
  operation, a second file operation, a path twice and an `http:` uri give `null`; an empty answer has no
  files. Server: `initialize` carries `closingLabels: true`, `rename: {prepareSupport: true}` and
  `resourceOperations: ['rename']`; `workspace/configuration` with two items is answered with two
  `{renameFilesWithClasses: 'always'}`; error `-32010` becomes `message`, any other error is thrown;
  `rename` waits 60 s; labels arrive on the stream, malformed ones are left out. Repository: `rename`
  sends the pending text of every open file first; without a server `prepareRename` and `rename` give
  both parts `null`, `importsFor` just `null`; after an error all give `null`.
- [ ] **Step 2: Run them, expect failures.** `flutter test test/_core/dart_analysis test/code_view/dart_analysis_repository_test.dart`
- [ ] **Step 3: Implement.** `toFilePath()` on a server's uri is guarded, as `DartWorkspaceEdit._pathOf`
  does. An action of the ⌘. menu that renames or creates a file stays out of the menu: add the test for
  `rename` beside the one for `create`.
- [ ] **Step 4: Run them, expect PASS.** `flutter analyze` clean.
- [ ] **Step 5: Commit.** `feat(dart_analysis): rename, overridden members and closing labels`

### Task 2: A change of several files, and its undo

**Files:**
- Create: `lib/code_view/controller/project_changes.dart`, `lib/code_view/models/project_change.dart`
- Modify: `lib/code_view/data/code_files_repository.dart` (`rename`), `lib/code_view/controller/code_tabs_controller.dart` (`replaceFile`), `lib/code_view/controller/code_workspace.dart`, `test/support/memory_code_files_repository.dart`
- Test: `test/code_view/project_changes_test.dart`, `test/code_view/code_files_repository_test.dart`, `test/code_view/code_tabs_controller_test.dart`, `test/code_view/code_view_navigation_test.dart` (the tab, the tree and `goBack` through `CodeWorkspace`)

**Interfaces:**
- Produces:

```dart
/// One file: its text and its path before and after.
typedef FileChangeStep = ({String from, String to, String before, String after});

@immutable
final class ProjectChange {
  const ProjectChange(this.files);
  final List<FileChangeStep> files;
  ProjectChange get reversed;
}

/// Why nothing was changed.
sealed class ProjectChangeRefusal {}
final class FilesChanged extends ProjectChangeRefusal { final List<String> paths; }
final class FileExists extends ProjectChangeRefusal { final String path; }
/// `notPutBack`: files that could not get their old text or name again.
final class WriteFailed extends ProjectChangeRefusal {
  final String path;
  final String reason;
  final bool changedMeanwhile;
  final List<String> notPutBack;
}

/// `refusal` is `null` when it was done; `unsaved`: open files that stay unsaved.
typedef ProjectChangeResult = ({ProjectChangeRefusal? refusal, int unsaved});

final class ProjectChanges extends ChangeNotifier {
  ProjectChanges({required ICodeFilesRepository files, required CodeTabsController tabs, required String root});
  static const int kept = 10;
  bool get busy;
  /// The text of `path` now: of its tab when it is open, else of the disk.
  Future<String> textOf(String path);
  Future<ProjectChangeResult> apply(ProjectChange change);
  /// The newest change that `document` is still as it left it; `null` without one.
  ProjectChange? undoable(CodeDocument document);
  ProjectChange? redoable(CodeDocument document);
  Future<ProjectChangeResult> undo(ProjectChange change);
  Future<ProjectChangeResult> redo(ProjectChange change);
  /// `document` goes its own way: its next ⌘Z is the editor's (after a refused undo).
  void release(CodeDocument document, ProjectChange change);
}

// ICodeFilesRepository
/// Throws [io.FileSystemException] when [to] exists; the content and the mode stay.
Future<void> rename(String from, String to);

// CodeTabsController
/// The tab of `from` shows `to` now, at the same place among the tabs, active if it was, with the caret
/// where it was.
Future<void> replaceFile(String from, String to);
```

How `apply`, `undo` and `redo` work (one method for all three; undo applies `reversed`):

1. `busy`; every path is inside `root`; `to` of a renamed file does not exist. Letter case alone
   (`Box.dart` → `box.dart` on macOS) is not "exists".
2. Every file is as `before`: an open one by its editor's text (line breaks do not count), and when it
   has no unsaved edits also by its stamp on disk; a renamed one has no unsaved edits; any other one by
   its text on disk, exactly.
3. Write: the renamed file, the files that are not open (`expected` is the stamp read in step 2), then
   the open documents, in one undo step each. For an undo the editor's own `undo()` is used when it gives
   the wanted text, for a redo `redo()`; else the text is replaced as a change of the app
   (`changeAsApp`). An open document that had no unsaved edits is saved without `beforeSave`.
4. Anything fails: what was written is written back, in reverse order. The result names the file, and
   those that could not be put back.

- [ ] **Step 1: Write the failing tests**, with `MemoryCodeFilesRepository` and real `CodeDocument`s:
  three files (one closed, one open and clean, one open with unsaved edits elsewhere) → texts, stamps,
  `dirty` false, false, true and `unsaved` 1; a closed file with `\r\n`, `\n` and `\r` keeps each; each
  way a file can differ in step 2 → `FilesChanged` with its path and no write at all (`writes` is empty);
  a write that fails at the second and at the last file → everything as before, `WriteFailed`; a path
  outside `root` is refused; undo, redo and undo again, each with all files and `dirty` checked; two
  changes undone one after the other, the newest first; an eleventh change drops the first; after typing
  `undoable` is `null`, after the editor's undo of the typing it is there again; after `release` it is
  `null`; a renamed file: tab index, active tab, caret, `goBack`, the tree and `CodeViewState.tabs` have
  the new path, and undo brings the old one back; two calls at once: the second is refused as busy (it
  returns `FilesChanged` with no paths). Repository, on a temporary folder: `rename` keeps the mode,
  refuses an existing target, changes letter case.
- [ ] **Step 2: Run them, expect failures.** `flutter test test/code_view/project_changes_test.dart test/code_view/code_files_repository_test.dart test/code_view/code_tabs_controller_test.dart`
- [ ] **Step 3: Implement.** `CodeWorkspace` makes `changes` and disposes it; the scroll position of a
  replaced tab goes to its new `CodeTabView`; diagnostics published for the old path are dropped. The
  watch reports the app's own writes too: they reload nothing (same stamp).
- [ ] **Step 4: Run them and `flutter test test/code_view`, expect PASS.** `flutter analyze` clean.
- [ ] **Step 5: Commit.** `feat(code_view): one change of several files, with its undo`

### Task 3: What F2 does

**Files:**
- Create: `lib/code_view/controller/code_rename_controller.dart`, `lib/code_view/controller/rename_planner.dart`, `lib/code_view/models/rename_plan.dart`, `lib/_core/dart_analysis/generated_files.dart`
- Modify: `lib/code_view/controller/dart_analysis_controller.dart` (`renameFor`), `lib/code_view/controller/code_workspace.dart` (`planRename`)
- Test: `test/code_view/code_rename_controller_test.dart`, `test/code_view/rename_planner_test.dart`, `test/_core/dart_analysis/generated_files_test.dart`

**Interfaces:**
- Consumes: Task 1's repository methods; `ProjectChanges.textOf`, `ProjectChange`.
- Produces:

```dart
enum CodeRenameNotice { nothing, readOnly, generated, failed, starting, unavailable, changed }

/// What the server wants changed for one new name.
typedef CodeRenameFound = ({
  String oldName, String newName, LspLocation declaration, DartProjectEdit edit,
  /// Whether the code is still the one it was found for.
  bool Function() isCurrent,
  /// How often Dart files had changed on disk when the server was asked.
  int diskChanges,
});

final class CodeRenameController extends ChangeNotifier {
  bool get open;             // the field is shown
  LspRange? get range;       // the name under it
  String get name;           // selected in it
  bool get searching;        // 300 ms after Enter
  String? get error;         // the reason below it
  /// Opens the field at the caret; what to say when there is none, `message` in the server's words.
  Future<({CodeRenameNotice? notice, String? message})> show();
  /// `null` when it stays open with an [error], or was dismissed.
  Future<({CodeRenameFound? found, CodeRenameNotice? notice})?> submit(String newName);
  void dismiss();
}

/// `unknown`: the server did not say which imports to correct.
enum FileRenameObstacle { exists, unsaved, parts, unknown }

final class RenamePlan {
  final String oldName, newName;
  /// Files with the number of places, that of the caret first, the others by path.
  final List<({String path, int places})> files;
  final bool overrides;              // the warning
  final int generated;               // generated files among them
  final ({String from, String to})? fileRename;
  final FileRenameObstacle? obstacle; // why the box is not offered
  /// More than the open file, a file name, an obstacle or a warning.
  bool get needsList;
  /// The change to apply, with the file's name and the imports or without.
  ProjectChange change({required bool renameFile});
}

final class RenamePlanner {
  /// `null` when an edit does not fit the text ("The code changed meanwhile").
  Future<RenamePlan?> plan(CodeRenameFound found, {required String caretPath});
}

/// `.g.dart`, `.freezed.dart`, `.gr.dart`, `.config.dart`, `.mocks.dart`, `.gen.dart`, or a folder `generated`.
bool isGeneratedDartFile(String path);

/// [edits] in [text], every other character as it is, its line breaks included.
String withTextEdits(String text, List<LspTextEdit> edits);
```

Rules:

- `show` asks `prepareRename` and `definition` at the same time. The declaration in a generated file:
  `generated`. An empty `placeholder`: the class around the caret from `documentSymbols`, its
  `selectionRange` and name; everything after is asked there.
- A new name equal to the old one closes the field and changes nothing. Spaces around it are cut off.
- An edit of the text, a caret move that is not the field's, or `dismiss` ends everything on its way.
- An edit fits when the text it replaces is empty, contains the old name without its leading `_`, or is a
  quoted uri that ends with the name of the renamed file. One that does not, a file outside the project,
  or edits that overlap: `plan` gives `null`.
- `overrides`: from the declaration follow `overridden` while it stays in the project, at most 10 steps;
  `true` when it leaves it and the name at that place is the old name.
- `obstacle`: `parts` when the file has a `part` whose file name begins with its own name and a dot.
- The imports are asked for once, when a file rename is offered, so that `change` needs no server.

- [ ] **Step 1: Write the failing tests.** Controller: every notice; the server's message on F2; a
  refused name stays with its reason, and the next submit removes it; `searching` after 300 ms, not
  before; each way of dropping (edit, caret, dismiss, dispose) during `show` and during `submit`; the
  constructor without a name, also in the second class of a file; a submit while one runs does nothing.
  Planner: counts and order; each of the forms an edit can have (see above); one place that does not fit
  → `null`; a file outside → `null`; the warning over two steps in the project, none for a class, none
  when the chain ends in the project; each obstacle; `change` with and without the file: imports of
  other files, a file that has both kinds of edits, a file that only has an import; `needsList` for each
  reason and `false` for a local variable. `withTextEdits`: `\r\n`, `\r`, an edit at the end without a
  line break, an insert, an emoji before the place.
- [ ] **Step 2: Run them, expect failures.** `flutter test test/code_view/code_rename_controller_test.dart test/code_view/rename_planner_test.dart test/_core/dart_analysis/generated_files_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and `test/_core/controller`, expect PASS.** `flutter analyze` clean.
- [ ] **Step 5: Commit.** `feat(code_view): what F2 finds and changes`

### Task 4: F2, the list, the message and ⌘Z

**Files:**
- Create: `lib/code_view/widgets/code_rename_field.dart`, `lib/code_view/widgets/code_rename_dialog.dart`, `lib/code_view/widgets/code_rename_notice.dart`
- Modify: `lib/code_view/widgets/code_editor_view.dart`, `lib/code_view/widgets/code_view.dart`, `lib/_core/localization/intl_en.arb`, `lib/_core/localization/intl_ru.arb`
- Test: `test/code_view/code_rename_field_test.dart`, `test/code_view/code_rename_dialog_test.dart`, `test/code_view/code_rename_test.dart`

**Interfaces:**
- Consumes: `CodeRenameController`, `RenamePlanner`, `ProjectChanges`.
- Produces: `CodeEditorView({…, Future<VoidCallback?> Function(CodeRenameFound found)? onRename, ProjectChanges? changes, …})`;
  `onRename` prepares the change and gives back what shows the list and makes it;
  `Future<({bool renameFile})?> showRenameList(BuildContext context, RenamePlan plan, {required String root})`.

Strings (en / ru; counts are ICU plurals in both):

| Key | English | Russian |
| --- | --- | --- |
| `codeRenameNothing` | Nothing to rename here | Здесь нечего переименовать |
| `codeRenameGenerated` | This name comes from a generated file | Это имя из сгенерированного файла |
| `codeRenameChanged` | The code changed meanwhile | Код за это время изменился |
| `codeRenameCount` | {places} places, {files} files | {places} мест, {files} файлов |
| `codeRenameOverrides` | {name} overrides a method from outside the project. After the rename it no longer does. | {name} переопределяет метод не из проекта. После переименования это перестанет работать. |
| `codeRenameGeneratedFiles` | {count} generated files: run the generator afterwards | Сгенерированных файлов: {count}. После переименования запустите генератор |
| `codeRenameFile` | Rename the file: {from} → {to} | Переименовать файл: {from} → {to} |
| `codeRenameFileExists` | {to} already exists: the file keeps its name | {to} уже есть: имя файла не изменится |
| `codeRenameFileUnsaved` | The file has unsaved edits and keeps its name | В файле есть несохранённые правки, его имя не изменится |
| `codeRenameFileParts` | The file has generated parts and keeps its name | У файла есть сгенерированные части, его имя не изменится |
| `codeRenameFileUnknown` | The imports could not be checked: the file keeps its name | Не удалось проверить импорты: имя файла не изменится |
| `codeRenameAction` | Rename | Переименовать |
| `codeRenameDone` | Renamed: {places} places in {files} files | Переименовано: {places} мест в {files} файлах |
| `codeRenameUnsaved` | {count} files are unsaved | Не сохранено файлов: {count} |
| `codeRenameUndo` | Undo | Отменить |
| `codeRenameNotUndone` | Not undone: {files} changed since | Не отменено, с тех пор есть изменения: {files} |
| `codeRenameNotUndoneWrite` | Not undone: {file} could not be written | Не отменено: не удалось записать {file} |
| `codeRenameNotWritten` | Nothing was renamed: {file} could not be written | Ничего не переименовано: не удалось записать {file} |
| `codeRenameHalfDone` | {file} could not be written, the change stays in: {files} | Не удалось записать {file}, изменение осталось здесь: {files} |
| `codeRenameHalfUndone` | {file} could not be written, the change was undone in: {files} | Не удалось записать {file}, изменение отменено здесь: {files} |

Behavior not told by the spec:

- The field is placed like the ⌘. menu's, over the name instead of below the caret; it is at least 160 px
  wide and grows with the text. What `CodeActionsOverlay` does with focus, scrolling, taps outside, an
  input method and a page that covers the code holds for it too: share that code rather than copy it.
  The list of completions, the hints, the hover card and the ⌘. menu close when it opens.
- The list is a dialog like `CodeReferencesDialog`. Paths are relative to the project. With the warning
  "Cancel" has the focus, else "Rename". While it is shown an edit on disk is noticed by Task 2's check.
- The message is above the tabs' content, not in the editor: it stays when the tab changes. "Not undone"
  names at most three files, then "…". `ProjectRenames` of the workspace keeps it, so it is there
  whether the code is shown or not; one about files that could not be put back stays until it is closed.
- Enter does nothing in the code while a sent name is worked on or files are written; any other edit drops
  the rename.
- ⌘Z and ⇧⌘Z: `CodeShortcutUndoIntent` and `CodeShortcutRedoIntent` are taken with a `_WhenAction` while
  `undoable`/`redoable` gives a change that touches another file or a file's name; otherwise the editor
  handles them. A refused undo shows the message and calls `release`.
- A list is shown only while the code of that tab is still shown and has the focus.
- F2 does nothing while `ProjectChanges.busy`.

- [ ] **Step 1: Write the failing tests.** Every row of the spec's table with real key events through
  `CodeView`, `CodeWorkspace` and the two memory repositories; the list's rows, order, count, checkbox
  (on, off, each obstacle), warning with its focus, Enter, Esc, a click on each button; the message, its
  10 s, "Undo", the unsaved count; ⌘Z after typing (first the typing, then everywhere), refused, then
  only here; ⇧⌘Z; ⌘Z after a rename within one file is the editor's; another tab, Settings and Chat
  while the server searches: no list, nothing changed; F2 in a read-only file, in `pubspec.yaml`, without
  a server; F2 while the ⌘. menu is open; English and Russian strings with 1, 2 and 5.
- [ ] **Step 2: Run them, expect failures.** `flutter test test/code_view/code_rename_field_test.dart test/code_view/code_rename_dialog_test.dart test/code_view/code_rename_test.dart`
- [ ] **Step 3: Implement.** `flutter pub get` regenerates the strings.
- [ ] **Step 4: Run them, `test/code_view` and `test/_core/localization`, expect PASS.** `flutter analyze` clean.
- [ ] **Step 5: Commit.** `feat(code_view): rename on F2`

### Task 5: Closing labels

**Files:**
- Create: `lib/code_view/controller/closing_labels.dart`, `lib/code_view/widgets/code_closing_labels.dart`
- Modify: `lib/code_view/controller/code_document.dart` (`labels`), `lib/code_view/controller/code_workspace.dart`, `lib/code_view/widgets/code_editor_view.dart`, `lib/app_settings/models/app_settings.dart` (`closingLabels`, `true`), `lib/app_settings/widgets/general_settings_section.dart`, `lib/workspace/widgets/workspace_config_widget.dart`, both ARB files
- Test: `test/code_view/closing_labels_test.dart`, `test/code_view/code_closing_labels_test.dart`, `test/app_settings/app_settings_test.dart`, `test/app_settings/general_settings_section_test.dart` (new)

**Interfaces:**
- Consumes: `IDartAnalysisRepository.labels`.
- Produces:

```dart
/// By document line, joined: `// Column, Center`.
Map<int, String> labelTexts(List<DartClosingLabel> labels);

/// [labels] after the text went from [before] to [after]: those above the changed lines stay, those
/// below move along, and among the changed lines they go with the closing brackets, in their order.
/// Where it is not clear which bracket that is, the label goes.
Map<int, String> movedLabels(Map<int, String> labels, List<String> before, List<String> after);

// CodeDocument
ValueListenable<Map<int, String>> get labels;
void setLabels(List<DartClosingLabel> labels);

// CodeViewRegistry, pointed at the setting by the workspace scope
final ValueNotifier<bool> closingLabels;
```

- Strings: `settingsClosingLabels` "Closing labels" / "Подписи закрывающих скобок";
  `settingsClosingLabelsHint` "Gray notes in Dart code that say which widget a bracket closes" /
  "Серые подписи в коде Dart: какой виджет закрывает скобка".
- The painter lies over the editor like `CodeLinkLine` (no hit test, clipped to the code, not over the line
  numbers or the find panel). It draws from the paragraphs the editor's `indicatorBuilder` notifier has,
  two characters after the end of the line and after the mark of a folded block, in `colors.muted`, and
  keeps the laid out texts by label. A fold changes which document line a paragraph is
  (`codeLines.index2lineIndex`).
- Labels move on every edit: at most 0.1 ms for 5,000 lines (the lines are compared by identity first).
- Off: nothing is painted and nothing is moved; on again: the last labels of the server, moved since.

- [ ] **Step 1: Write the failing tests.** `labelTexts`: order of the server for one line, two lines.
  `movedLabels`: a letter on the label's line, Enter above, on and below it, the line deleted, a paste of
  several lines, the whole text formatted, an undo. Widget: a label is painted at the end of its line
  (record the canvas), not with the switch off, comes back with it on, moves with scrolling both ways, is
  not over the numbers or the find panel, is hidden with a folded block while the one on its closing line
  stays; a click on it puts the caret at the end of the line; ⌘A ⌘C copies the text without labels; the
  editor scrolls no further than before; read-only files and `pubspec.yaml` have none. Settings: `true`
  without a value and for a wrong one, saved, the switch.
- [ ] **Step 2: Run them, expect failures.** `flutter test test/code_view/closing_labels_test.dart test/code_view/code_closing_labels_test.dart test/app_settings`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and `test/code_view`, expect PASS.** `flutter analyze` clean.
- [ ] **Step 5: Commit.** `feat(code_view): closing labels`

### Task 6: The real server, speed, documents, delivery

**Files:**
- Modify: `test/integration/dart_analysis_test.dart`, `README.md`, `docs/PLAN.md` (Russian; the item "Переименование по F2 …" done), this plan and the spec where the build differs

- [ ] **Step 1: Tests against the real server** (`DART_LSP_TEST=1`), in a project in a temporary folder,
  through `CodeWorkspace` with the real files repository. After each rename and after its undo the whole
  text of every file is compared and the project has no errors: a local variable; a class with its
  `State`, over three files, one open with unsaved edits, with its file and the imports, `part of`
  included; a private field with its parameter; a constructor without a name; a name in a pattern; an
  import prefix; an overriding method (the warning, over one step in the project); a wrong name, a taken
  name, a name of Flutter (the reasons); F2 right after typing in two files. Closing labels: they come for
  an open file, follow an edit, and come again after the server slept.
- [ ] **Step 2: Measure** in a profile build, on a 5,000-line file with 500 labels, with the harness of the
  ⌘. menu's measurement: scrolling, and typing 60 letters in its middle; the branch and its base in
  alternation, the order swapped every pair, at least 6 pairs of short runs; build and raster over 8.3 ms,
  and the time per key. Also the time from Enter to the list for `CodeDocument` in this repository.
  Numbers go into the notes folder and the commit message.
- [ ] **Step 3: README.md** (the list of the Code view) **and `docs/PLAN.md`.**
- [ ] **Step 4: The full suite** in three parallel parts, with nothing else running; `flutter analyze`.
- [ ] **Step 5: Commit.** `test(code_view): rename and labels against the real server`, `docs: rename and closing labels`
- [ ] **Step 6: Delivery,** after the final review: the change goes uncommitted into the user's checkout, where
  nothing else may have changed the same files; analyze and the tests of the touched folders run there;
  the user is told it is ready and asked to press F2 and look at the labels. Commit and push only when
  they say so, after a scan for secrets, e-mail addresses and personal paths.
