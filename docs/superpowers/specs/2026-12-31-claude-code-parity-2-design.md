# What flarness takes over from Claude Code, part two

Status: chosen by Claude on 2026-12-31. The owner asked to find what else is worth taking over and
left the choice open ("decide yourself"), so every decision here is Claude's proposal and open to change.
Part one: [2026-12-28](2026-12-28-claude-code-parity-design.md).

## Why

The agent now works alone for longer, and the user's part has moved to reading what it did and
getting it merged. That is where the app still sends the user elsewhere: to the browser for the
checks of a pull request, to the terminal for a session begun there, and to typing "in the third
file, the line with…" to say what is wrong with a change.

**Goal:** review, correct and merge the agent's work without leaving flarness.
**Not a goal:** a terminal, a schedule, a voice call, plugins, or a client of GitHub.

| Stage | What | Agents |
| --- | --- | --- |
| 1 | Comments on the lines of a change | all |
| 2 | The pull request of the branch: its checks, and the failed ones to the agent | all |
| 3 | Go on with a session begun in the terminal | those that list their sessions |
| 4 | Keys for changing chats; "Show in Finder" and "Copy path" for files | all |
| 5 | The messages sent before with ↑; keys for the menus under the field | all |
| 6 | A review whose findings stand at the lines | all |
| 7 | Archive a chat | all |
| 8 | A side question | those that can fork |

A stage does not need a later one. Each is a commit or several, with tests first.

## Compared with Claude Code's desktop app (its documentation, 2026-12-31)

| There | Here |
| --- | --- |
| Comment on lines of a diff | stage 1 |
| Status of the pull request and its checks | stage 2 |
| `/resume` lists the sessions of the terminal | stage 3 |
| Keys for the next and the previous session; the menu of a file | stage 4 |
| Auto-fix and "Merge when ready" | no: both act on a shared repository without asking |
| ↑ in the terminal brings back what was sent; keys for mode, model and effort | stage 5 |
| `/code-review` with a card of findings | stage 6 |
| Archive a session | stage 7 |
| A side question (`/btw`) | stage 8 |
| Terminal, schedules, plugins, voice | no, see "Not a goal" |

## Stage 1. Comments on the lines of a change

In the diffs of the Changes pane, and only there: cards in the feed and permission cards stay as they are.

```
      final total = cart.total;
[▪] + return Text('$total');
    ┌──────────────────────────────────────┐
    │ Format it as money, see formatPrice  │   ↵ Add   Esc
    └──────────────────────────────────────┘
─────────────────────────────────────────────
2 comments                        To the message
```

- A button appears beside the line under the pointer. A click opens a field below the line. Enter adds the
  comment, ⇧Enter is a new line, Esc closes the field. The button and the field stay in sight when long
  lines are scrolled. An empty comment is not added, or is deleted.
- A comment stays below its line, with a pencil and a bin. The files with comments show their number.
- **"To the message"** appends all comments of the chat to its message field and forgets them. It does not
  send: the user reads it, adds a sentence, and has the usual choice of sending, queueing or "Send now".
- Each comment is written with its file and a piece of the diff that ends with its line. A line number
  would be a guess: an agent reports the changed piece, not where it lies in the file, and the piece is
  what it can search for.
- A line has one comment. Opening another line keeps what was being written.
- Comments belong to a chat and live as long as the window, like the message of a commit.
- An agent can change its diff while it works. A comment whose line is no longer where it was is shown
  above the diffs of the file and is sent with the piece it was written on.

## Stage 2. The pull request of the branch

Under the branch in Changes, once the branch has an open pull request:

```
⑂ feature/cart → github.com/me/shop
  #12 Cart screen          ✗ 1 failed · 5 passed   ˅
     ✗ test (ubuntu)     Fix with the agent
     ✓ analyze
```

- Asked with `gh pr view`, only on GitHub and only when `gh` is signed in. Without either, nothing is shown.
- A click on the title or a check opens its page. Closed and merged pull requests are named as such.
- While checks run it is asked again every 30 s, as long as the window is in front and the project is
  selected. Otherwise with every refresh of the repository.
- **"Fix with the agent"** puts into the message field the name of the failed check and the end of its
  log, 200 lines at most (`gh run view --job … --log-failed`). A check that is not a GitHub Action has no
  log here: its address is given instead.
- The log is text from outside. It is quoted as a block and named as output, not as an instruction.
- Nothing is merged, re-run or commented.

## Stage 3. Go on with a session of the terminal

- "Continue a session…" in the menu of a project lists the sessions its agents know for this folder
  (ACP `session/list`): title, agent, when. Sessions that are a chat here already are not listed.
- A choice makes a chat with that session. Its history comes from the agent (`session/load`).
- Claude Code and Codex list their sessions. An agent that does not is not asked.
- A session still open in a terminal is not locked by anybody. The dialog says to close it there first.

## Stage 4. Keys and files

- ⌃Tab and ⇧⌃Tab: the next and the previous chat in the order of the sidebar.
- The menu of a file in Changes and in the explorer: "Show in Finder", "Copy path", "Copy relative path".

## Stage 5. The message field

- ↑ in the empty field puts in the last message sent in this chat, ↑ again the one before; ↓ goes back, and
  after the newest the field is empty again. Once the text is edited, ↑ and ↓ move the caret as usual.
- The list of suggestions and a waiting question keep their arrows.
- ⇧⌘M opens the menu of the mode, ⇧⌘I the one of the model, which has the effort in it; nothing happens in
  a chat without such a setting. ⌘/ opens the list of keys in Settings.

## Stage 6. A review at the lines

- "Review" in Changes puts a request into the message field and sends nothing: look for mistakes in the
  changes of this chat, change no file, and give every finding with the tool `comment_on_change`.
- `comment_on_change(path, code, comment)` is a tool of flarness for every agent. `code` is one or more
  lines as they stand in the change; the comment goes to the last of them. The tool looks for them in the
  diffs of the chat, the latest first, and says so when they are not there or not only there.
- A finding is a comment of stage 1 with the mark of the agent. The user edits or deletes it, and "Into the
  message" hands over what is left. So nothing is fixed that the user did not see.

## Stage 7. Archive a chat

- "Archive" in the menu of a chat takes it out of the sidebar and deletes nothing. A working chat cannot be
  archived. The open one gives way to "pick a chat".
- "Show archived chats" in the menu of the project shows them again, muted, until it is switched off; their
  menu has "Unarchive". Search finds them, marked.
- A message sent in an archived chat takes it out of the archive.

## Stage 8. A side question

- ⌘; opens a panel over the chat with a fork of it: it knows the whole conversation, and the chat learns
  nothing of it. Closing the panel deletes the fork; "Keep as a chat" does not.
- It is there only for an agent that can fork, and while the chat has a message and does not work.
- The fork is told not to change files. It is no guarantee: the permission mode is that of the chat.

## For every stage

As in part one: tests first, the full suite and `flutter analyze` before the commit, texts in English and
Russian, README and `docs/PLAN.md` updated.
