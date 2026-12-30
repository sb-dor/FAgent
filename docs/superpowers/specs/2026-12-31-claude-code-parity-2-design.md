# What Flarness takes over from Claude Code, part two

Status: chosen by Claude on 2026-12-31. The owner asked to find what else is worth taking over and
left the choice open ("decide yourself"), so every decision here is Claude's proposal and open to change.
Part one: [2026-12-28](2026-12-28-claude-code-parity-design.md).

## Why

The agent now works alone for longer, and the user's part has moved to reading what it did and
getting it merged. That is where the app still sends the user elsewhere: to the browser for the
checks of a pull request, to the terminal for a session begun there, and to typing "in the third
file, the line with…" to say what is wrong with a change.

**Goal:** review, correct and merge the agent's work without leaving Flarness.
**Not a goal:** a terminal, a schedule, a voice call, plugins, or a client of GitHub.

| Stage | What | Agents |
| --- | --- | --- |
| 1 | Comments on the lines of a change | all |
| 2 | The pull request of the branch: its checks, and the failed ones to the agent | all |
| 3 | Go on with a session begun in the terminal | those that list their sessions |
| 4 | Keys for changing chats; "Show in Finder" and "Copy path" for files | all |

A stage does not need a later one. Each is a commit or several, with tests first.

## Compared with Claude Code's desktop app (its documentation, 2026-12-31)

| There | Here |
| --- | --- |
| Comment on lines of a diff | stage 1 |
| Status of the pull request and its checks | stage 2 |
| `/resume` lists the sessions of the terminal | stage 3 |
| Keys for the next and the previous session; the menu of a file | stage 4 |
| Auto-fix and "Merge when ready" | no: both act on a shared repository without asking |
| `/code-review` with a card of findings | later: the comments of stage 1 are where findings would go |
| A side question (`/btw`) | later: a fork of the chat does nearly that today |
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

## For every stage

As in part one: tests first, the full suite and `flutter analyze` before the commit, texts in English and
Russian, README and `docs/PLAN.md` updated.
