# Click Navigation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With ⌘ held, names in Dart code look like links; a click opens the declaration, a click on a
declaration opens its uses (creations first), ⇧⌘-click opens the class of a variable, and the list can
open all its files.

**Architecture:** The LSP client learns type definitions and document symbols.
`CodeNavigationController` decides what a click means and which name is a link, `CodeWorkspace` opens
files, and the widgets only show. Which names can be links comes from a small lexer of our own, so the
underline never waits for the server.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, gen-l10n, `re_editor` (our fork, unchanged),
`dart language-server`. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-23-click-navigation-design.md`

## Global Constraints

- Dart files only, read-only tabs included; `pubspec.yaml` behaves exactly as today (no underline, and
  ⌘-click, ⇧⌘-click and F12 ask for the definition).
- ⇧F12 and a plain click do what they do today.
- An answer that comes after an edit, a caret move or a newer click is dropped.
- "Open all" opens at most 20 files; one step back returns to where the click was.
- Moving the pointer with ⌘ held over a 5,000-line file causes no late frames in profile mode.
- Colors only from `context.colors`, radii from `AppRadius`; strings in both ARB files; generated
  files are never edited; lints are not silenced; widgets never touch a repository.
- Repo text in English (`docs/PLAN.md` stays Russian, as it is).
- The work happens in a separate clone on the branch `click-navigation`, made from `main`; commit
  there, one task at a time. The user's own checkout gets the finished change uncommitted. Never use
  `git stash`. A task ends with its tests passing and `flutter analyze` clean.
- Never hot reload or restart the user's running FAgent. Move files to the Trash, do not delete them.

## What the real server answers (Dart 3.14.2, checked on 2026-12-24)

- With `hierarchicalDocumentSymbolSupport`, a symbol has `kind`, `name`, `range`, `selectionRange` and
  `children`. Kinds: 5 for a class, mixin and typedef, 10 for an enum, 3 for an extension type, 9 for a
  constructor. Constructors are named `Dog` and `Dog.named`.
- The references of `class Dog` include the names of its own constructors' declarations. Each starts
  between the constructor's `range.start` and its `selectionRange.end`: `Dog` in
  `factory Dog.parse(`, while `selectionRange` is only `parse`.
- They also include patterns: `case Dog(age: 1)` and `Dog(:final name) => …` in a switch expression.
- The definition of `Dog` in its own `const Dog(this.name)` is `class Dog`, not the constructor. A click
  there therefore opens the class line, as in VS Code.
- A type definition of something without a class (a function, a type name) is an empty list.

## Review Focus

- ⌘Tab away and back: the app never hears that ⌘ was released, and no name may stay underlined.
  Pinned in Task 4.
- A drag with ⌘ held that ends on a name: it selects text and opens nothing. Pinned in Task 2.
- A folded block above the pointer: the underline and the jump belong to the name under the pointer,
  not to the one as many lines higher. Pinned in Tasks 2 and 4.
- A sealed class used mostly in `switch`: its patterns are not "Created". Pinned in Task 3.
- "Open all" over a tab with unsaved edits: the edits stay and only the caret moves. Pinned in Task 3.

---

### Task 1: The LSP client: type definitions and document symbols

**Files:**
- Create: `lib/_core/dart_analysis/models/dart_symbol.dart`
- Modify: `lib/_core/dart_analysis/dart_analysis_server.dart`,
  `lib/code_view/data/dart_analysis_repository.dart`,
  `test/support/memory_dart_analysis_repository.dart`
- Test: `test/_core/dart_analysis/lsp_models_test.dart`, `dart_analysis_server_test.dart`,
  `test/code_view/dart_analysis_repository_test.dart`

**Interfaces:**
- Produces:
  - `enum DartSymbolKind { classLike, constructor, other }` (kinds 3, 5 and 10; 9; the rest)
  - `final class DartSymbol { String name; DartSymbolKind kind; LspRange range; LspRange selectionRange; List<DartSymbol> children; static List<DartSymbol> listFromJson(Object? json); }`
  - on `DartAnalysisServer`: `Future<List<LspLocation>> typeDefinition(String path, LspPosition position)`,
    `Future<List<DartSymbol>> documentSymbols(String path)`
  - on `IDartAnalysisRepository`: `typeDefinition(String path, String text, LspPosition position)` and
    `documentSymbols(String path, String text)`, both empty without a server or on an error
  - on `MemoryDartAnalysisRepository`: `onTypeDefinition`, `onDocumentSymbols`, shaped like
    `onDefinition` and `onFormat`

- [ ] **Step 1: Write the failing tests**
  - `DartSymbol.listFromJson` on a class (kind 5) with a constructor child (kind 9, `Dog.named`) gives
    `classLike` with one `constructor` child and both ranges; kinds 10 and 3 give `classLike`, 12 gives
    `other`; an entry without a valid range is skipped; `null` gives an empty list.
  - `initialize` declares `typeDefinition` with `linkSupport: true` and `documentSymbol` with
    `hierarchicalDocumentSymbolSupport: true`.
  - `typeDefinition` reads a `Location` and a `LocationLink`; `documentSymbols` sends the file's URI.
  - The repository sends pending text before either request and answers empty while asleep.
- [ ] **Step 2: Run them:** `flutter test test/_core/dart_analysis test/code_view/dart_analysis_repository_test.dart`.
  Expected: compile errors for the missing names.
- [ ] **Step 3: Implement** next to `definition` and `references`, through the existing `_at` and `_ask`.
- [ ] **Step 4: Run them again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dart_analysis): type definitions and document symbols`

### Task 2: What a click opens

**Files:**
- Modify: `lib/code_view/controller/code_navigation_controller.dart`,
  `lib/code_view/widgets/code_editor_view.dart`, `lib/code_view/widgets/code_view.dart`,
  `lib/_core/localization/intl_en.arb`, `intl_ru.arb`
- Test: create `test/code_view/code_navigation_controller_test.dart`; extend
  `test/code_view/code_definition_test.dart`

**Interfaces:**
- Consumes: `typeDefinition` and `documentSymbols` of Task 1.
- Produces:
  - `enum CodeJumpKind { definitions, typeDefinitions, references }`
  - `typedef CodeJump = ({CodeJumpKind kind, String name, List<LspLocation> locations, Set<String>? constructors, bool alwaysList})`;
    `alwaysList` is `true` only for ⇧F12, which lists even one reference, as today; `constructors` holds the names after the dot (`{'named', 'parse'}`) when the references are those
    of a class, and is `null` for everything else
  - on `CodeNavigationController`: `Future<CodeJump?> jumpFrom(LspPosition position, {bool toType = false})`,
    `Future<CodeJump?> jumpFromCaret()` (replaces `definitionAtCaret`), `referencesAtCaret()` as today
    (the declaration included), with the kind `references`, `alwaysList: true` and no `constructors`
  - `CodeEditorView.onJump` becomes `Future<bool> Function(CodeJump jump)?`

- [ ] **Step 1: Write the failing controller tests** (memory repository):
  - a use: `jumpFrom` gives `definitions` with the server's locations and never asks for references
  - the declaration of a variable (the definition answered holds the position, same file): gives
    `references` without the location that starts where the definition does; `constructors` is `null`
  - the declaration of a class: also without the locations of its own constructors' declarations (the
    rule in "What the real server answers"); `constructors` is `{'named', 'parse'}` for `Dog`,
    `Dog.named` and `Dog.parse`; `static Dog read()` keeps its location
  - a definition at the same range in another file is a use, not the declaration
  - `jumpFromCaret` with the caret right after the name `Dog|` counts as on the name
  - `toType: true` asks only for the type definition and gives `typeDefinitions`
  - `pubspec.yaml`: `jumpFrom` with and without `toType` gives `definitions`, even on a declaration
  - an edit, a caret move or a second `jumpFrom` between the question and any of its answers gives
    `null`; after an edit no further request goes out
- [ ] **Step 2: Write the failing widget tests** in `code_definition_test.dart`:
  - ⌘-click asks at the clicked character (`position` equals line 1, character 4)
  - ⌘-click on a declaration with one use opens that use; with two opens "References to other (2)";
    with none shows "No references"
  - F12 on a declaration does the same
  - ⇧⌘-click with the caret elsewhere asks for the type definition at the clicked character, opens it,
    and leaves a collapsed selection at the click in the file it left; without an answer it shows
    "No class found"
  - ⌘ held, press on one name, release on another 100 px away: nothing is asked
  - ⌘-click past the end of a line: nothing is asked
  - a folded block above: ⌘-click asks for the document line of the clicked name
- [ ] **Step 3: Run both files.** Expected: FAIL.
- [ ] **Step 4: Implement**
  - The check for "on the declaration" uses the start of the identifier around the position, and
    `lspRangeContains`. The class is the symbol whose `selectionRange` is the definition's range.
  - Extract the pointer's position from `_onPointerHover` into one method that the click uses too.
  - A click counts when the primary button went down with ⌘ held and came up within
    `kPrecisePointerPanSlop` of that place. The jump still starts after the frame. With ⇧ the selection
    is first collapsed to its extent, because the editor has extended it to the click.
  - `CodeView._jump` opens a single location directly unless `alwaysList`.
  - Strings: `codeNoClass`: "No class found" / "Класс не найден"; `codeClassesTitle`:
    "Classes of {name} ({count})" / "Классы {name} ({count})".
- [ ] **Step 5: Run** `flutter test test/code_view`. Expected: PASS, the old tests included.
- [ ] **Step 6: Commit** `feat(code_view): a click on a declaration opens its uses, ⇧⌘-click the class`

### Task 3: The list: creations first, "Open all"

**Files:**
- Create: `lib/code_view/controller/code_creation.dart`
- Modify: `lib/code_view/controller/code_navigation_controller.dart` (the `CodeReference` record),
  `code_workspace.dart`, `code_tabs_controller.dart`,
  `lib/code_view/widgets/code_references_dialog.dart`, `code_view.dart`, both ARB files
- Test: create `test/code_view/code_creation_test.dart`; extend `code_definition_test.dart`,
  `code_view_navigation_test.dart`, `code_tabs_controller_test.dart`

**Interfaces:**
- Consumes: `CodeJump.constructors` of Task 2.
- Produces:
  - `bool isCreation(String line, {required int start, required int end, required Set<String> constructors})`
  - `CodeReference` gains `bool created`
  - `CodeWorkspace.referencesFor(List<LspLocation> locations, {Set<String>? constructors})`: created
    rows first, each part in today's order
  - `List<CodeReference> firstOfEachFile(List<CodeReference> rows)` in the controller file
  - `CodeWorkspace.openAllLimit = 20` and `Future<bool> openAll(List<CodeReference> rows)`: `false` when
    no file could be opened
  - `Future<CodeDocument?> CodeTabsController.openAll(List<CodePlace> places)`: the first one opened
  - `showCodeReferences` returns `List<CodeReference>?`: the picked row alone, or all rows shown

- [ ] **Step 1: Write the failing tests of `isCreation`** (constructors `{'named'}`), as a table:

  | Line | Created |
  | --- | --- |
  | `final d = Dog('a');` | yes |
  | `final b = Dog<Map<String, List<int>>>(1);` | yes |
  | `return Dog.named('a');`, `items.map(Dog.named)`, `f = Dog.new;` | yes |
  | `run(Dog(` (the call goes on below) | yes |
  | `Dog.read('a')`, `final Dog d;`, `<Dog>[]`, `/// Uses [Dog].`, `class Cat extends Dog {` | no |
  | `if (x case Dog(age: 1))`, `Dog(:final name) => name,`, `Dog() when old => 1,`, `Dog() \|\| Cat() => 1,` | no |

  A call is a pattern when `case` stands right before the name, or when its closing `)` on the same
  line is followed by `=>`, `when` or `||`.
- [ ] **Step 2: Write the failing tests of the list**
  - a class with two creations and one other use shows "Created", its two rows, "Other uses", its row;
    ↓ and Enter skip the headings; ↓ past the visible rows still reveals the highlighted row
  - a group without rows (also after the filter) has no heading; a list with `constructors: null` has none
  - "Open all" opens each file once at its first shown row, in the order shown, with the first active;
    with the filter `main.dart` only that file; ⌘Enter does the same; without matches it is disabled
  - 21 files: the button says "Open the first 20", and 20 tabs open
  - a missing file is skipped; when it is the first, the second is shown; when all are missing, the
    message "No references" shows and the history stays empty
  - afterwards one ⌃- shows the file and caret of the click
  - an open tab with unsaved edits keeps its text and stays unsaved
  - the tabs controller notifies once for all 20 files, so no file flashes by
  - the dialog fits at 900×600 in `en` and `ru`
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement**
  - `openAll` of the tabs reads the files at the same time, skips `PathNotFoundException`, adds the tabs
    in order, sets the carets, activates the first and calls `_changed()` once. The caret code is shared
    with `open`.
  - Headings are 28 high, rows stay 44 (`itemExtentBuilder`); `_reveal` counts the headings above.
  - The button stands at the right of the title; tooltip "⌘Enter".
  - Strings: `codeReferencesCreated` "Created" / "Создаётся"; `codeReferencesOther` "Other uses" /
    "Другие места"; `codeOpenAll` "Open all" / "Открыть все"; `codeOpenFirst` "Open the first {count}" /
    "Открыть первые {count}".
- [ ] **Step 5: Run** `flutter test test/code_view`. Expected: PASS.
- [ ] **Step 6: Commit** `feat(code_view): creations first in the list, and Open all`

### Task 4: Names look like links while ⌘ is held

**Files:**
- Create: `lib/code_view/controller/dart_names.dart`, `lib/code_view/widgets/code_styled_ranges.dart`
- Modify: `lib/code_view/controller/code_navigation_controller.dart`,
  `lib/code_view/widgets/code_diagnostic_spans.dart`, `code_editor_view.dart`
- Test: create `test/code_view/dart_names_test.dart`, `test/code_view/code_link_test.dart`; extend
  `code_navigation_controller_test.dart`

**Interfaces:**
- Produces:
  - `final class DartNames { DartNames(String text); LspRange? at(LspPosition position); }`: one pass over
    the text, then a binary search
  - on `CodeNavigationController`: `ValueListenable<LspRange?> get link`,
    `void linkAt(LspPosition? position)`; the `DartNames` are kept until `codeLines` is another object
  - `TextSpan styledRanges(TextSpan span, List<({int start, int end, TextStyle style})> ranges)`: the
    cutting that `diagnosticSpans` does now, moved; the first range wins where two meet

- [ ] **Step 1: Write the failing tests of `DartNames`**
  - names: `Dog`, `dog`, `_x`, `$y`, `a1`; the end of a range is excluded
  - none: reserved words (`class`, `this`, `return`, `void`, `null`), numbers (`0xFF`, `1e5`), spaces
  - contextual keywords (`static`, `get`, `async`, `await`, `required`, `late`, `show`, `of`, …) are names
    only right after a `.`: `static` in `static int x` is none, `of` in `Theme.of(context)` is one
  - none in `//`, `///`, nested `/* /* */ */`, `'…'`, `"…"`, `'''…'''` over lines, `r'$dog'`
  - in strings: `dog` in `'$dog'`, `name` in `'${dog.name}'`, and `b` in `'${f('${b}')}'`
  - after an unterminated `'abc` the next line is code again; an unterminated `'''` or `/*` runs to the
    end without an error
  - a text with emoji before the name keeps UTF-16 columns
- [ ] **Step 2: Write the failing tests of the link**
  - controller: `linkAt` on a name sets the range and notifies once for two moves within one name; on a
    space, `null`; an edit clears it, a caret move does not; `pubspec.yaml` never has one
  - widget, with the pointer over `other`: ⌘ down underlines exactly `other` in `colors.accent` without a
    pointer move, and ⌘ up removes it; moving to another name moves it; leaving the editor removes it
  - the cursor over the name is `SystemMouseCursors.click` while the link is there, and
    `SystemMouseCursors.text` after
  - `AppLifecycleState.inactive` removes it; a pointer move afterwards, with ⌘ reported up, brings nothing
  - with ⌘ held the hover card does not open after 500 ms, and an open one stays (its text can be copied)
  - scrolling with ⌘ held: the underline goes to the name now under the pointer
  - with a folded block above, the underline is on the pointed line; with a warning on the same name the
    link's straight line shows, and the wavy one is back after
  - a read-only tab has links; with the parameter hints open a link still shows
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement**
  - `DartNames` reads `codeLines.asString(TextLineBreak.lf)`, folded blocks included, on the first `linkAt`
    after an edit.
  - The view keeps the last pointer position while the pointer is over the editor, and calls `linkAt` on a
    pointer move, on ⌘ down or up (`HardwareKeyboard.instance.addHandler`, which always returns `false`)
    and on a scroll. `AppLifecycleListener.onInactive` and the pointer's exit call `linkAt(null)`.
  - `link` calls `editing.forceRepaint()`. The editor keeps laid-out lines by their span, so only the lines
    whose span changed are laid out again.
  - The hand: a `MouseRegion` with `opaque: false` and `hitTestBehavior: HitTestBehavior.translucent`
    above the editor, rebuilt alone by `link`, with `cursor: MouseCursor.defer` without a link.
  - Every listener and handler goes in `_detach` or `dispose`.
- [ ] **Step 5: Run** `flutter test test/code_view`. Expected: PASS.
- [ ] **Step 6: Commit** `feat(code_view): names are underlined while ⌘ is held`

### Task 5: The real server, speed, documents, delivery

**Files:**
- Modify: `test/integration/dart_analysis_test.dart`, `README.md` (line 99), `docs/PLAN.md` (line 248)

- [ ] **Step 1: Test against the real server** (`DART_LSP_TEST=1`), through a `CodeNavigationController`
  on a file that exists only in the editor, with a `Dog` that has an unnamed, a named and a factory
  constructor, a static method and a pattern:
  - a click on `dog` in `dog.say()` gives the variable, and with `toType` gives `class Dog`
  - a click on `Dog(` in a creation gives the constructor or the class of `Dog`
  - `class Dog` gives its uses without its own constructors; `isCreation` marks exactly the creations
  - a class used once gives one location
- [ ] **Step 2: Measure** in a separate profile build with its own data folder and bundle id, and write
  the numbers into the commit message:
  - `DartNames` on 5,000 lines, compiled with `dart compile exe`: at most 4 ms
  - the pointer moved over 300 names with ⌘ held in a 5,000-line file, then the same while scrolling, three
    runs each: no frame over 8.3 ms. If one is late, run the base the same way before calling it ours.
- [ ] **Step 3:** Update `README.md` and `docs/PLAN.md`.
- [ ] **Step 4:** `flutter analyze`, the full `flutter test` and the opt-in server tests pass. Commit
  `docs: click navigation`.
- [ ] **Step 5:** After the whole-branch review: check that nothing in the user's checkout overlaps, apply
  the change there uncommitted, run `flutter pub get`, `flutter analyze` and
  `flutter test test/code_view test/_core/dart_analysis` there, and tell the user it is ready. Do not
  restart their app.
