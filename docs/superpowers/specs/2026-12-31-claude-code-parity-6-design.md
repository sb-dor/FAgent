# More of Claude Code in flarness, part 6

Decided and built in the night of 2026-12-31, as parts 2 to 5: the user asked for more of Claude Code and left
the choice open.

## Stage 1. A long chat

- When the end of the feed is out of sight, a round button above the message field goes back to it. It has a
  dot when something was added below meanwhile.
- ⌥↑ and ⌥↓ go to the previous and the next message of the user, from the one in the window. After the last
  one ⌥↓ goes to the end. The row gets no frame and the search of the chat is not touched. In the code editor
  and in a message field with text these keys keep their meaning there.

## Stage 2. Open in another editor

- "Open in VS Code", "Open in Cursor", "Open in Android Studio", "Open in IntelliJ IDEA", "Open in Xcode" in the
  menu of a project, only for those installed. For a chat in its own copy the folder is that of the copy.
- Found by the name of the app in `/Applications` and `~/Applications`, where their installers put them; opened
  with `open -a <app> <folder>`. Windsurf and Zed are known too. Xcode gets the workspace or the project of
  `ios/` or `macos/`, and is offered only when one of them is there.
- With one editor the row names it, with several there is one row "Open in…" with a list.
- macOS only, like `Show in Finder`; elsewhere the rows are not shown.

## Stage 3. The end of a pull request

- When the pull request of the branch is merged and the open chat works in a copy, its card has "Archive the
  chat". A chat whose agent works cannot be archived. Nothing is archived by itself: the copy may hold files
  that are not committed.

## Stage 4. A command from the message field

- A message that starts with `!` is a command: Enter runs it in the folder of the chat with the shell of the user
  and sends nothing to the agent. The field shows that it is a command.
- What it printed comes back as a block in the message field, with the command and its exit code, for the user to
  add words and send. The end of a long output is kept: 200 lines, 16 KB.
- It can be stopped, and is ended after 10 minutes, when its chat is deleted and when the app closes. It goes on
  while another chat is shown; its output waits for its own. It has no terminal: a program that asks gets no answer.
- A second command waits in the field until the first one ended and Enter is pressed again. The output of the
  first waits for that too: under it the command would be a message.
- Only the user can start one. A text that something else puts into the field (a check, a comment) never starts
  with `!`.

## Not taken

- Archiving by itself after a merge: see stage 3.
- Quoting the selected text of an answer: every paragraph is a selection of its own there, so a quote across two
  is not possible yet.

## For every stage

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README and
`docs/PLAN.md` updated.
