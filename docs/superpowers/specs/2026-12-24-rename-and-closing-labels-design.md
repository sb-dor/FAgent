# Rename on F2 and closing labels

Stage 4, the last one of the "chat + coding" work.

## Why

The owner wants the editor to help while they write code, as in VS Code. Renaming by hand misses places,
and in a deep widget tree it is hard to see which bracket closes what.

## Today (checked 2026-12-24 on the real server, Dart 3.14.2)

- FAgent asks for neither. Edits of the server reach the open file only; nothing changes other files.
- **Size.** In this repository `CodeDocument` is 149 places in 38 files (1.5 s the first time, 0.4 s
  after), `editing` 541 places in 39 files (0.05 s), `dispose` 406 places in 116 files (15 s).
- **The server refuses** a name that is taken in the same class or hides another one, a keyword, a name
  that is not one, and anything declared in Flutter or the SDK. It says why, in English.
- **It does not warn** when the new name is that of a Flutter class (`Scaffold`), nor when the renamed
  method overrides one of Flutter's (`build` → `render`): the app then no longer works. Which method is
  overridden can be asked for (`dart/textDocument/super`).
- With a class it renames its `State` (`_PageState` → `_ScreenState`), and with a private field the
  public parameter made from it.
- **Files.** Asked to, it proposes to rename the file whose name is that of the class. It does not see
  that a file of the new name exists, does not correct imports in that answer
  (`workspace/willRenameFiles` does), and does not touch `part 'box.g.dart'`.
- On a constructor without a name it renames the constructor, not the class.
- **Closing labels** come by themselves once asked for at the start, 7 ms after a change: for calls of
  constructors and typed lists over several lines. None come for files of Flutter.

## What the user sees

### Rename

| Action | Result |
| --- | --- |
| F2 on a name (also where it is only used) | A field over the name, the old name selected |
| Enter, the name is in this file only | It is changed at once |
| Enter, more is affected | A list to confirm: Enter renames, Esc goes back to the code |
| Esc or a click elsewhere, also during the search | Nothing changes |
| ⌘Z right after it, or "Undo" in the message | Everything is as before, in every file |

- **The list** shows what will change:

  ```
  CodeDocument → CodeFile            149 places, 38 files
    lib/code_view/controller/code_document.dart     12
    lib/code_view/widgets/code_view.dart             7
    …
  [✓] Rename the file: code_document.dart → code_file.dart
                               Cancel   Rename ⏎
  ```

  It appears when the change touches another file, when the file can be renamed too, or when there is a
  warning. The file of the caret comes first, the others by path. It scrolls; the rows open nothing.
- **The warning** in the list: "`dispose` overrides a method from outside the project. After the rename
  it no longer does." The focus is on "Cancel" then. When the project calls the overridden member through
  `super`, the server renames that call too, and the warning adds: "Calls such as super.dispose() become
  super.close() and may no longer compile."
- **When that could not be checked** the list says so in the same place, also for a change within one
  file: "Could not check whether this overrides a member from outside the project." The focus is on
  "Cancel" too.
- **Generated code:** when files made by a generator (`.g.dart`, `.freezed.dart`) are among them, the
  list adds "2 generated files: run the generator afterwards". A name declared in a generated file (a
  text of the localization, for example) cannot be renamed: "This name comes from a generated file".
- **The file** goes along when its name is that of the class; the box is ticked, and imports are
  corrected. Instead of the box a line says why not: a file of that name exists, the file has unsaved
  edits, it has generated parts (`part '….g.dart'`), which would no longer fit, or its imports could not
  be checked.
- **A name that cannot be used** stays in the field with the server's reason below it.
- **Slow:** after 0.3 s the field shows "Searching…". Esc stops waiting. After 60 s: "The search did not
  finish".
- **After it** a message at the bottom of the editor says "Renamed: 149 places in 38 files", with
  "Undo". It stays for 10 s. A rename within one file shows no message. The message belongs to the
  project: it is still there after a look at the chat or at another project, and its 10 s go on.
- **When files could not be put back** after a failed write, a message names them ("lib/page.dart
  could not be written, the change stays in: lib/box.dart") and stays until it is closed.
- **Enter** goes into the field, not into the code: also pressed again or held it does nothing while the
  rename is worked on. Any other edit of the code drops the rename.
- **On a constructor without a name** F2 renames the class.
- Strings and ordinary comments are left alone; `[Name]` in a doc comment is renamed.
- On a MacBook F2 is fn+F2, as in every app.

### What is saved

- Files that are not open, and open ones without unsaved edits, are on disk at once: agents and hot
  reload see the whole change.
- An open file with unsaved edits gets the change in the editor and stays unsaved. When there are any,
  the message adds "3 files are unsaved".
- Nothing is formatted by a rename. A save formats as always; ⌘S while files are being written waits for
  them first.

### Undo

- ⌘Z in an open file that is as the rename left it takes the rename back in all files, the file's name
  included. ⇧⌘Z right after that brings it back. Edits made after the rename are undone first, as always:
  then the file is as the rename left it again.
- **All or nothing.** When another file has changed since, nothing is taken back, because half a rename
  breaks the project. The message names the files: "Not undone: code_view.dart changed since". A
  second ⌘Z then undoes it in this file only; a ⌘Z held down stops at the message.
- "Undo" in the message does the same as ⌘Z, and counts edits in the open file as a change too.
- When files other than the one in front were changed by it, a message says "Undone in 38 files" or
  "Redone in 38 files" for 2 s. It stands beside a message that names files, never in its place.
- The last 10 renames of a project can be undone, the newest first, until the project is closed.

### Closing labels

```dart
      ),  // Column
    ),  // Scaffold
```

- Gray, after the end of the line. Two on one line: `// Column, Center`.
- Only drawn: they are not in the file, cannot be selected or copied, and do not make the code scroll
  further. A click on one puts the caret at the end of the line.
- While typing they go with their closing brackets until the server sends new ones. Among changed lines
  they keep the order of the brackets, as the server gives them; where it is not clear which bracket is
  meant, the label goes. The labels of lines inside a folded block are hidden with them; the one on its
  closing line stays.
- On from the start. A switch in the settings, next to "Format on save", turns them off at once.

## Approaches

1. **A field at the name, and a list when more than this file changes.** One Enter more, but the size is
   seen before 116 files change. **Chosen by the owner.**
2. A field, then everything at once, as VS Code does. Faster, with the size known only afterwards, and
   the file's name asked for separately.
3. A window with a preview for every rename, as in Android Studio. Slow for a local variable, the most
   frequent case. Not offered.

For the labels there is one sensible way. Text added to the lines themselves would change caret
positions and the width of the code, so they are painted over it, like the line under a link.

## How

- `DartAnalysisServer` gains `prepareRename`, `rename`, `renameFile` (the imports) and `overridden`; the
  start asks for closing labels and says the app can rename files, and the setting
  `renameFilesWithClasses` is answered with `always`. An action of the ⌘. menu that creates or renames a
  file is still not offered.
- **It builds on the fix of the undo steps** (`1377e91`, in `main`): without it typing before or
  after a rename on the same line joins its undo step.
- The warning follows `dart/textDocument/super` upwards from the declaration (F2 can be pressed on a
  use) until it leaves the project, and compares the name there with the old one: for a class the
  answer is the superclass.
- The server hears of files that are not open by a watch of its own, and asked right after a write it
  leaves places out. So the search waits until no Dart file has changed on disk for 1 s, and is made again
  when one changes during it.
- Until its first analysis is over the server knows only some files, and leaves out the imports of the
  others without a hint. So the imports are asked for after it: 60 s at most, then they count as not
  checked and the file keeps its name.
- **Before anything is written** every edit is checked: its file is inside the project, and the text it
  replaces is empty, contains the old name (without `_`), or is an import of the renamed file. The files
  must still be as they were when the list was made. If not: "The code changed meanwhile", and nothing
  is changed.
- **Writing:** all new texts are made first. Files that are not open keep their line breaks as they are; an
  open one is saved as always, with the break it mostly uses. Then the files on disk are written through the
  repository of the Code view, which refuses a file that changed; then the open documents. When a write fails,
  what was written is put back and the message names the file. A file is never renamed onto an existing one.
- A renamed file that is open keeps its tab, its place among the tabs, the caret and the scroll
  position, and the focus only if it had it: the user may be typing in the chat by then. Its older undo
  steps may go.
- What the renames did (each file before and after) is kept by the workspace of the project. An undo
  checks and writes as the rename does.
- A new controller holds the field and the search, free of widgets, one per document. What spans files
  belongs to the workspace.
- The labels are painted from the lines the editor has laid out, for the lines in view only.

## Limits and errors

- An answer that comes after an edit, or when the code is not shown any more, is dropped.
- One rename at a time; F2 does nothing while files are being written.
- Read-only files: "Read-only". No name at the caret, or code the server cannot read: "Nothing to rename
  here". A name from Flutter or the SDK: the server's reason. No server, or one that is still starting:
  the existing messages.
- Known gaps: the server renames calls such as `super.dispose()` with the method, though the member from
  outside keeps its name; the warning says so, and a call that no longer compiles has to be corrected by
  hand. No warning when only another class that implements the same method overrides one of Flutter's, nor
  for a new name that a Flutter class has. Names a generator makes of a class's
  (`_$OldState` of freezed) stay until they are corrected by hand; the hint about the generator says
  when to look.
- Not included: moving files, renaming in the explorer, choosing single places in the list, strings and
  comments, `pubspec.yaml`, a "Rename" row in the ⌘. menu.

## Done when

- Tests cover each row of the table, the warning, the file with every reason against it, generated files, a
  changed file, a failed write that is put back, mixed line breaks, unsaved files, undo and redo with and
  without changed files, two renames undone one after the other, and the labels with folds, scrolling, typing
  and the switch.
- Tests against the real server cover a local name, a class over several files with its file and
  imports, a private field with its parameter, a constructor without a name, an overriding method and a
  wrong name. The project is analyzed without errors after a rename and after its undo.
- Scrolling and typing in a 5,000-line file with 500 labels causes no more late frames than before.
- `flutter analyze` is clean, the full suite passes, and the strings are in both ARB files.
