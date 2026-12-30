# Quick fixes and "Wrap with…" on ⌘.

Stage 3 of the "chat + coding" work. Stage 4 (rename on F2, closing labels) gets its own design.

## Why

The owner wants the editor to help while they write code, as in VS Code: wrap a widget, add a missing
import, take a piece out into its own widget, without typing it by hand.

## Today (checked 2026-12-24 on the real server, Dart 3.14.2)

- FAgent never asks for code actions, and answers nothing to the edits a server sends by itself.
- The server offers what is needed. With the caret in a `Text` of a list: 27 actions, among them 13
  "Wrap with…", "Remove widget", "Move widget down", "Extract Widget". At an error: imports, "Create
  method", "Create class", "Remove unused import". It offers a fix from anywhere on the error's line.
- The list takes 1 to 12 ms. The first search for an import takes 0.7 s in a small project and 1 s in
  this repository.
- Most actions carry their edit. "Wrap with widget…" and "Create method" mark the places to fill in, as
  a snippet does. "Extract…" is a command: the server sends the edit back in a request of its own.
- Without a name, "Extract Local Variable" calls the variable `i`. With a wrong name the server changes
  nothing and says why ("Class name must not contain ' '."). It checks the names of variables and
  methods against others, but not the name of a new widget: `Page` twice in one file is accepted.
- Some actions touch other files: "Ignore … in `analysis_options.yaml`", "Move 'Page' to file".

## What the user sees (Dart files of the project)

| Action | Result |
| --- | --- |
| ⌘. in the code | The menu opens at the caret, for the caret or the selected text |
| Typing in the menu | Filters the rows: `pad` leaves "Wrap with Padding" |
| ↑↓, Enter or a click | Applies the row and closes the menu; the caret is in the code again |
| Esc, a click elsewhere, scrolling the code | Closes the menu, changes nothing |
| ⌘Z after it | Takes the whole change back in one step |
| The caret rests on a line with something to fix | A yellow light bulb left of the line number; a click opens the menu |
| The caret rests on the name of a widget | A gray light bulb, an outline; a click opens the menu |

- **The rows** have three groups with headings: "Fixes", "Change the code" (wrap, remove, extract,
  convert), "Whole file" ("Organize Imports", "Fix All"). "Ignore …" comes last among the fixes. A
  group without rows has no heading. The names are the server's, in English, as in VS Code.
- **After the change** the caret stays on the same code. Where the server marks places to fill in, Tab
  goes through them like in a snippet: "Wrap with widget…" selects `widget`, "Wrap with
  StreamBuilder" the stream.
- **"Extract…"** turns the menu into one field for the name, with a suggestion selected (`NewWidget`,
  `newMethod`, `value`). Enter applies. A name that cannot be used stays in the field with the reason
  below it, and the code is not touched.
- **The light bulb** appears 0.3 s after the caret stopped on a line that has an error, a warning or
  a hint, and only when there is a fix other than "Ignore …". Without one it is gray where the
  server can change the widget at the caret (wrap, remove, convert): on its name, and on `child:`,
  which can become `children:`. Its column is always there in Dart files, so the text does not move
  when it appears.
- **Nothing to offer:** "Nothing to change here" at the bottom of the editor. No answer within 0.3 s:
  the menu opens with "Searching…". A search that fails says "The search did not finish".

## Approaches

1. **A menu at the caret, changes in the open file only.** Quick for the most frequent action,
   "Wrap with…", and one ⌘Z always takes everything back. **Chosen by the owner.**
2. The same with changes in other files. Needs new files, unsaved tabs and an undo that spans files.
   Can come later on top of 1.
3. A window in the middle like ⌘P, with a preview of the change. Slower for "Wrap with…", and it
   covers the code.

## How

- `DartAnalysisServer` gains `codeActions(path, range, only)` and `perform(command)`. The capabilities
  name code action literals, the edits FAgent accepts, and Dart's `snippetTextEdit`.
- The server's `workspace/applyEdit` is accepted only while a command of ours runs, and its edits
  become the answer of `perform`. Any other one is refused. The reason in the server's
  `window/showMessage` during the command is the error shown under the name.
- An action is listed when it can only change the open file: its edit names this file alone, or it is
  one of the commands Extract Method, Extract Local Variable, Extract Widget, Inline Local Variable,
  Organize Imports and Fix All. All others, "Sort Members" among them, are left out. A command that
  answers with another file after all changes nothing and says so.
- Before "Extract Widget" the name is compared with the names declared in the file
  (`documentSymbol`).
- The edits go through `applyTextEdits` as one undo step and the places to fill in through
  `SnippetSession`, as completion does today. Diagnostics move with the edit as they do for formatting.
- A new controller holds the menu and the light bulb (what to ask, rows, filter, highlighted row,
  name, error), free of widgets, one per document like the navigation. The menu's widget is placed like
  the completion list. An open completion list, hover card or parameter hints close when it opens.
- ⌘. is matched so that it works with a Russian keyboard layout too.

## Limits and errors

- An answer that comes after an edit or a caret move, or when the code is not shown any more, is
  dropped. So is a change whose text is not the one it was made for.
- The light bulb asks once per place where the caret stops, 1 to 10 ms of the server's time. Typing
  asks nothing before a pause of 0.3 s. A caret that moves along its line keeps a yellow bulb, and a
  gray one until it rests.
- When the server slept and works again, the bulb comes back without a move of the caret.
- Read-only files (Flutter and packages): "Read-only", no light bulb. `pubspec.yaml` and other files:
  nothing.
- No server, or one that is still starting: the existing messages.
- Not included: changes in other files, a preview, "Quick fix" in the hover card, fixes for the whole
  project, names of the actions in Russian.

## Done when

- Tests cover each row of the table, the three groups, the places to fill in, a wrong and a taken
  name, an answer with another file, an answer that comes late, and one ⌘Z.
- Tests against the real server cover a wrap, an import, "Extract Widget" with a good and a bad name,
  and "Organize Imports".
- ⌘. is tried with real keys in the running app, with the English and the Russian layout: macOS gives
  ⌘. a meaning of its own ("cancel").
- Moving the caret through a 5,000-line file with errors causes no more late frames than before.
- `flutter analyze` is clean, the full suite passes, and the strings are in both ARB files.
