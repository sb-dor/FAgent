# Click navigation in Code: visible links, usages and "Open all"

Extends `2026-11-05-code-navigation-design.md`. ⌘-click and F12 already open the declaration, and
⇧F12 lists the references.

## Why

The owner wants to click an object and get its class and file, and to reach every place where a class
is created. Most of it exists, but nothing on screen shows it, and a click on a declaration does
nothing useful.

## What the user sees (Dart files, read-only tabs included)

| Action | Result |
| --- | --- |
| ⌘ held, pointer over a name | The name is underlined in the accent color and the pointer is a hand |
| Plain click | Places the caret, as today |
| ⌘-click or F12 on a use (`Dog()`, `dog`, `dog.say()`) | The declaration: the constructor or class, the variable, the method |
| ⌘-click or F12 on the declaration itself (`class Dog`, `final dog`) | Where it is used: one place opens directly, several open the list, none shows "No references" |
| ⇧⌘-click on a variable or an expression's name | The class of its type (`dog` → `class Dog`); "No class found" when it has none |
| ⇧F12 | The references, as today |

- **The underline** appears for any identifier under the pointer that is not a keyword, in code only
  (not in comments or strings, except names in an interpolation). Words such as `of`, `show` or
  `type`, which are keywords only in some places, are underlined where they are names
  (`Theme.of(context)`, `static X of(…)`). It needs no answer from the server, so it is immediate.
  It goes away when ⌘ is released, the pointer leaves, the text changes or the window loses focus.
  The hover card does not open while ⌘ is held.
- **The list for a class** has two groups: "Created" first, then "Other uses". The declarations of its
  own constructors are not listed. For every other name the list has no groups.
- **"Open all"** is a button in the list. It opens every file of the rows shown (after the filter),
  each once, at its first row, and shows the first of them. More than 20 files: the button says
  "Open the first 20" and does that. ⌘Enter presses it. Back (⌃-) returns to where the click was, in
  one step.
- **A slow search** (a click, F12 or ⇧F12 without an answer for 300 ms) says "Searching…" at the
  bottom of the editor until the answer comes or the search is dropped. One that failed or
  took too long (a minute for the uses) says "The search did not finish", not "No references".
- After ⇧⌘-click only the caret is at the clicked place; no text becomes selected.

## Approaches

1. **Like VS Code: a use opens the declaration, ⇧⌘-click opens the class of a variable.** Familiar,
   and each click has one meaning. The class of a variable takes one more key. **Chosen by the owner.**
2. ⌘-click on a variable opens its class at once, or the variable's declaration when the class is
   outside the project. One key fewer, but the same click leads to different kinds of places.
3. Open every place in its own tab without a list. Rejected: a popular class would open dozens of tabs.

## How

- `DartAnalysisServer` gains `typeDefinition` and `documentSymbol`; the initialize capabilities name
  them. The real server supports both providers. In a four-line project it answered definition, type
  definition and references in 0.1–0.2 s. In a real one the references are slow at first: in this
  repository the first search of a name takes 4 to 18 s, and 20 s right after the start. So
  `references` may take 60 s; the other requests keep their 10 s.
- A click is "on the declaration" when the definition answered is the range that holds the clicked
  position in the same file. Then the references are asked for, without that declaration. Two kinds
  of declarations have another definition:
  - for a value of an enum the server answers the enum, or the constructor the value calls. When the
    definition is elsewhere in the same file, a symbol of `documentSymbol` with that name at the
    clicked place, constructors left out, makes it a declaration. A definition in another file asks
    for no symbols;
  - for the variable of `for (final item in items)` it answers nothing. Then the references are asked
    for, and one that starts at the clicked name is the declaration.
- "Created" is a reference followed by `(` (after optional type arguments), or by the name of one of
  the class's constructors. The constructors come from `documentSymbol` of the declaring file, so a
  static method such as `Dog.parse(` stays in "Other uses". Patterns (`case Dog(…)`, `Dog(…) => …`,
  `final Dog(…) = …`) and comments create nothing, so they are "Other uses" too.
- The clicked position comes from the pointer (`codePositionAt`), not from the caret, so Shift does
  not disturb it. Columns are counted by the width of a character; a line that is not plain ASCII is
  laid out once and measured, because an emoji or a CJK character has a width of its own.
- The underline is painted in a layer of its own in front of the editor (`code_link_line.dart`). The
  editor does not know of it and lays out nothing for a link.
- Controllers stay free of widgets: the choice of what to open lives in `CodeNavigationController`,
  the opening in `CodeWorkspace`.

## Limits and errors

- An answer that comes after an edit, a caret move or another click is dropped, as today. So is one
  that comes when the code is not shown any more (Settings, another tab) or the focus went from the
  editor to something else in the app, such as the chat. The window losing the focus drops nothing.
- A dropped search is not canceled on the server: it goes on there, and its answer is ignored.
- No server, or one that is still starting: the existing messages.
- `pubspec.yaml`: nothing changes; its names get no underline.
- A file that is gone is skipped by "Open all".
- Not included: implementations of an abstract class, a call hierarchy, an inline preview.

## Done when

- Tests cover each row of the table, the underline (⌘ down and up, pointer moves, focus loss), the two
  groups, "Open all" with the filter, with 21 files and with a missing file, and one step back.
- A test against the real server covers a variable, a creation, a class with one use and with several.
- Moving the pointer with ⌘ held over a 5,000-line file causes no late frames in profile mode.
- `flutter analyze` is clean, the full suite passes, and the strings are in both ARB files.
