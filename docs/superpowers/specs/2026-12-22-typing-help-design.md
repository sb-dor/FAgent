# Typing help: snippets, parameter hints, pubspec.yaml

Stage 2 of the "chat + coding" work. Stage 1 is `2026-12-22-chat-and-code-layout-design.md`; stages
3 (quick fixes and "Wrap with…" on ⌘.) and 4 (rename) get their own designs.

## Intent

The user wants the editor to help while they type, "as in Visual Studio Code", and named four
extensions as the model: Flutter Snippets (alexisvt), Flutter Plus (plugfox), Dart and Flutter
(Dart-Code). They know the short names from these extensions and want them to work here. Typing must
stay as light as it is now.

## Today (checked 2026-12-22 on the real server, Dart 3.14.2)

- Completion, auto-import, diagnostics, hover, go to definition and format on save work, through one
  `dart language-server` per project. It sleeps while the code is hidden and needs a few seconds to
  wake.
- The server has its own snippets: `stful`, `stless`, `stanim`, `main`, `class`, `fun`, `for`,
  `forin`, `if`, `ife`, `do`, `while`, `switch`, `try`, and `test` in test files. FAgent has none of
  its own and no way to add any.
- The server answers `textDocument/signatureHelp` in about 6 ms. FAgent never asks.
- The server completes `pubspec.yaml`: package names (3 970 entries for `flu`, 0.09–0.19 s; the
  client narrows them) and the latest version after `name: `. The first version request comes back
  empty after up to 3 s, while the server looks it up on pub.dev; the next one is answered in 12 ms.
  FAgent opens only `.dart` files on the server.
- `Snippet.parse` reads stops, placeholders and mirrors. It drops variables, keeps the first value
  of a choice, and does not know transforms such as `${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/}`.
- Licences: the snippet files of all four extensions are MIT. Copies must carry the copyright
  notice. FAgent has no screen that shows licences.

## Goals

- The short names of Flutter Snippets and Flutter Plus work in `.dart` files, with code that fits
  today's Flutter.
- The user's own snippets in the VS Code format work in every project.
- The parameters of a call are visible while it is typed.
- Package names and versions complete in `pubspec.yaml`.
- No late frames while typing, in Dart and in `pubspec.yaml`.

## Non-goals

- Quick fixes, "Wrap with…", rename.
- Snippets of a project (`.vscode/*.code-snippets`) and for files other than Dart.
- An editor for snippets inside FAgent.
- Running `flutter pub get` after a change of `pubspec.yaml`; completion in `analysis_options.yaml`.

## Approaches

The set of built-in snippets:

- **A. One updated set (chosen by the user on 2026-12-22).** The two extensions merged, without
  duplicates and without what the server offers, rewritten where the code is out of date. The
  familiar short names stay. Costs more work once.
- **B. All 118 as they are.** Quick, but two or three rows for the same thing, and some insert code
  that no longer compiles (`inheritFromWidgetOfExactType`) or that lints reject (`Key? key`).

Where they are matched:

- **In the app, merged into the server's answer (our call).** Works while the server is asleep or
  starting, and the user's file goes the same way.
- Sending them to the server is not possible: it has no such request.

## What the user sees

### Snippets

- In a `.dart` file, from the second letter of a word, the completion list also has the snippets
  with a short name that starts with the word (case ignored). A row shows the snippet icon, the
  short name that matched, and the description. A snippet has one row, however many short names it
  has.
- Short names with other characters (`@macro`, `doc-image`, `==`) work too: the word is the longest
  text before the caret that begins a short name, and all of it is replaced. A name that starts with
  a symbol is offered only as the first thing on its line, so `a ==` offers nothing.
- Order: a snippet whose short name is exactly the word comes first, unless the server has an entry
  with exactly that name (a variable `stack` wins over the snippet; keywords and the server's own
  snippets do not count). "Exactly" counts case: `row` is the snippet, `Row` is the class. Then the
  first four of the server's entries that start with the word and those named exactly like it, the
  other snippets, the server's own snippets, the rest of its entries that start with the word, and
  those that only contain it. (The snippets came after all that start with the word at first: `st`
  begins about 40 classes, so nobody saw them.) In `doc-im` or `@m` the server knows only the part
  after the symbol, so its entries come after the snippets.
- Not offered after a `.`, in a string and in a comment on the caret's line. Snippets that belong in
  a doc comment (`@macro`, `doc-image`, …) insert their own `///`.
- Enter or Tab inserts, Tab and ⇧Tab move between the stops, as with the server's snippets now.
- New: at a stop with a choice (`mainAxisAlignment: MainAxisAlignment.▮`) the list opens with the
  options. ↑↓ choose, Enter or Tab puts the option in, the next Tab goes to the next stop. Typing
  narrows the options; anything else may be typed instead.
- New: a class snippet names the class after the file (`user_card.dart` → `UserCard`).
- While the server sleeps, starts or takes longer than 300 ms, the snippets are shown alone. When
  its answer comes, the list is filled up; a row the user already moved to stays highlighted.
- Settings → General, below "Format on save": **Flutter snippets**, a switch, on by default. It
  covers the built-in set only.

### The user's snippets

- Settings → General: **My snippets**, a button **Open** and the state: "None yet", "12 snippets",
  the error with its line ("Line 14: a comma is missing"), or "The file cannot be read". The valid
  snippets of the last good read stay in use.
- **Open** creates the file if it is missing, with one commented example, and opens it in the
  system's editor for JSON. The file is `snippets/dart.json` in FAgent's support folder and has the
  format of VS Code's `dart.json`: `prefix` (a text or a list), `body` (a text or a list of lines),
  `description`; comments and trailing commas are allowed. A file from VS Code can be pasted whole.
- A saved change works at once, without a restart.
- A user's snippet takes its short names from the built-in set and from the server's snippets: with
  a user's `stl`, the built-in one is still found as `fstless`; with a user's `stful`, the server's
  row is hidden. A variable or class with exactly that name still comes first.

### Parameter hints

- After `(` or `,` in a call, and on ⇧⌘Space anywhere in one, a card above the line shows the
  signature with the current parameter in bold and in the accent colour, and the first paragraph of
  the documentation.
- It follows the caret and the text, also on a click inside the same call, and closes on Esc, when
  the caret leaves the call, when text is selected, on a click outside the editor and when the tab
  changes. With the completion list open the card is above the line and the list below; with no room
  above, the card goes below and the list hides it. Esc closes the list first, then the card.
- No parameter is bold when the server points at none (it does so after the last positional
  parameter).

### pubspec.yaml

- Typing a package name under `dependencies` offers names from pub.dev, and after `name: ` the
  latest version. The name typed in full comes first. ⌃Space works as in Dart. Errors the server
  finds in the file are underlined.
- There is no list when accepting its first row would change nothing, so Enter makes a new line.
  Inside a package only `version:` completes; nothing does in block scalars, in comments and after
  `sdk:`.
- Its icon is the package or value icon; Enter and Tab insert `drift: `, and the list for the
  version opens by itself.
- The server itself reads the package list and versions from pub.dev, as it does in VS Code. FAgent
  sends nothing.

### Licences

- Settings → General: **Open-source licences**, a button that opens Flutter's licence page. It shows
  every package FAgent uses and the notices of the two snippet collections.

## The built-in set

118 snippets in the two files become 104 rows of data:

- **Dropped (7):** `fblocprov` (built on an API Flutter removed), `main`, `try`, `test`/`unitTest`
  (the server's), `doc-disabled` (empty), `wrapWithBuilder` (needs a selection; stage 3), `timeout`
  (a call after a `.`, where the server offers the method itself).
- **Merged (7 pairs, both short names stay):** `fstless` + `stl`, `fstful` + `stf`, `fscaff` +
  `scaffold`, `finitlf` + `initS`, `frow` + `row`, `fcol` + `col`, `fstream` + `strBuilder`.
- **Rewritten by these rules:** `super.key`; a widget snippet is an expression, without a trailing
  `,` or `;`; a statement or declaration ends with `;`; collections are typed; blocks that only
  existed to be replaced (`Container()`, `null`) become `const Placeholder()` in a stop; no
  `// ignore:` lines except where the code needs one; formatted as `dart format` does.
- **Imports:** `package:flutter/material.dart` is deprecated since Flutter 3.47 in favour of
  `package:material_ui/material_ui.dart`, and the old one is right for older projects. `mateapp` and
  `fimpmat` have a choice of the two, the old one first because it needs no dependency; `cupeapp`
  has the same choice of the two Cupertino packages. `mateapp` and `cupeapp` also import
  `dart:async`. Other snippets import nothing, except those that are an import themselves.
- **Deprecated:** the choice of `meta` leaves out `alwaysThrows`, which `package:meta` deprecates.

The data is `assets/snippets/dart.json` in the VS Code format, with the two licences beside it.

## How it works

- **`Snippet.parse`** gets the variables it needs (`TM_FILENAME`, `TM_FILENAME_BASE`,
  `TM_DIRECTORY`, `CURRENT_YEAR`, `CURRENT_MONTH`, `CURRENT_DATE`) and learns: transforms with a
  regular expression and `/upcase`, `/downcase`, `/capitalize`, `/camelcase`, `/pascalcase`; nested
  placeholders with variables; mirrors that take the text of the placeholder with the same number;
  the options of a choice. An unknown variable gives its default or nothing. A broken regular
  expression leaves the text as it is.
- **`SnippetSession`** learns two things, so that a file from VS Code works whole: a mirror with a
  transform is updated when Tab leaves the stop, as in VS Code; typing over a placeholder that has
  other stops inside drops those stops and the session goes on. Today it ends there.
- **`ISnippetsRepository`** and `SnippetsRepositoryImpl` (app-wide, in `Dependencies`): reads the
  built-in set when the first Dart tab or Settings opens, reads and watches the user's file, and
  gives the current list with the state for Settings as a `ValueListenable`, and `openUserFile()`.
  Its `library` and its watcher close in `dispose`. A small reader turns comments and trailing
  commas into plain JSON and keeps line numbers.
- **`DartCompletionController`** merges snippets into its list. The merge is a plain function of the
  word, the line before the caret, the server's items and the snippets, tested as a table. "In a
  string or comment" is decided from the caret's line alone; a line inside a multi-line string may
  offer snippets, which is accepted.
- **When the server becomes ready** and the list is still open on the same word, the controller asks
  again. Today a sleeping server gives an empty answer and nothing asks a second time.
- **Signature help** is its own controller per tab, because it lives and closes apart from the
  completion list. It asks through `IDartAnalysisRepository.signature(...)`, drops outdated answers
  as completion does, and waits 50 ms after an edit. The server is told of the capability on
  `initialize`.
- **`pubspec.yaml`** is opened on the server with the language `yaml`. Everything that asks "is this
  a file the server knows" uses one predicate; formatting and the unsaved-file exception of the
  server's sleep stay with `.dart`. An open `pubspec.yaml` starts the server like a Dart file. Files
  in subfolders (a monorepo) count too.
- **Large answers.** Package names are asked for from the second letter, once per word, and narrowed
  in the app while the word grows; the app asks again only if the server marked the answer as
  incomplete. Dart completion keeps asking after every pause. An answer for `flu` is about 1 MB and
  takes about 6.5 ms to decode, and shorter words give more, so the connection decodes messages over
  256 KB in another isolate and still delivers all messages in their order.
- **A key without its colon.** The server cannot read a file in which a word without a colon is the
  first key of its mapping, so it offers nothing for a package typed above all others. For the
  request the word gets a colon; the server is sent the true text right after it.
- **Versions.** The server knows the versions of a package new to the project only once it looked the
  name up. After an empty version answer the app has it do that (`completionItem/resolve` of the
  name) and asks once more, if the caret is still there; for a name the server does not offer, it
  asks once more after 3 s.

## Done when

- Tests, mirroring `lib/`:
  - the parser: every new form above, against the bodies of both extensions;
  - the built-in set: 104 snippets, no short name twice, every short name of a kept snippet found
    (the list is in the test), every body parsed; with `DART_LSP_TEST=1`, each one inserted in its
    place gives no error and no deprecation on the real server, except the import choice;
  - the session: transforms on a mirror, typing over a placeholder with stops inside;
  - messages over 256 KB, between small ones, arrive whole and in order;
  - the merge table: order, exact names with case, names with symbols, after a `.`, in strings and
    comments, one letter, the switch off, a user's snippet over a built-in one;
  - the list: alone while the server sleeps, filled up later, the highlighted row kept; choices with
    ↑↓, Enter, Tab and typing;
  - the user's file: created, read with comments, broken, fixed, deleted while running;
  - parameter hints: shown, followed, nested calls, Esc order, closing, outdated answers;
  - `pubspec.yaml`: names, a version, the version list opening by itself, an empty first answer;
    in Chat it starts no server;
  - the three rows in Settings and the licence page, in both languages, light and dark, 900×600.
- Measured in a profile build: building the list with 104 built-in and 500 user snippets takes at
  most 1 ms per keystroke; no late frame while typing a package name; 80 keystrokes in 5 000 lines
  stay within 6 s of CPU, as after stage 1.
- `flutter analyze` is clean, the full `flutter test` passes, new strings are in both ARB files, and
  `docs/PLAN.md` and `README.md` mention the stage.

## Left to the builder

Names and files within the project's rules, the look of the card (the hover card is the model), the
exact words of Settings, and how the real-server test places each snippet.
