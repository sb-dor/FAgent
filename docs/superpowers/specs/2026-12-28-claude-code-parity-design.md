# What FAgent takes over from Claude Code

Status: approved by the owner on 2026-12-28.

## Why

FAgent runs Claude Code, but a part of what Claude Code can do does not reach the user: the agent cannot
ask a question, nobody notices that it waits, and its edits cannot be taken back. The owner chose the
whole list on 2026-12-28.

**Goal:** give bigger tasks to an agent and stay in control without leaving FAgent.
**Not a goal:** a full git client, a copy of the terminal, or features that need one agent to pretend to be
another client.

Six stages, each with its own plan, commit and working result. A stage does not need a later one.

| Stage | What | Agents |
| --- | --- | --- |
| 1 | Questions with options, notifications | questions: Claude, Codex; notifications: all |
| 2 | Undo what a turn did to the files | all |
| 3 | Commit, push and pull request from Changes | all |
| 4 | Subagents in groups, "Send now", the next message suggested, fork a chat | see the stage |
| 5 | The agent taps, types and scrolls in the running app | all |
| 6 | A chat in its own copy of the project (git worktree) | all |

## Checked on 2026-12-28

Read in claude-agent-acp 0.96.0 and codex-acp 2.5.0, or tried in throwaway projects.

- Claude's adapter **turns `AskUserQuestion` off** for a client that does not declare
  `clientCapabilities.elicitation.form`. FAgent declares none.
- Every update of a subagent carries `_meta.claudeCode.parentToolUseId`. FAgent journals the raw frame and
  does not read the field.
- Both adapters take `_session/steering` and `session/fork`. Gemini has no steering.
- The adapter publishes prompt suggestions to JetBrains AIR only. The open way is
  `_meta.claudeCode.emitRawSDKMessages: [{type: 'prompt_suggestion'}]`: they come as
  `_claude/sdkMessage`. Suggestions are already on in every session, so showing them costs nothing more.
- **Snapshots:** `git add -A` and `git write-tree` with a copy of the index and an object folder outside
  the repository. The index and the repository's objects stay as they were, untracked files are included,
  ignored ones are not. 0.06 s in this repository. Restoring gave the same `git status` as before.
- **Taps:** `evaluate` of the VM service sent pointer events and text to a debug app that has no extra
  code. Tried on `flutter-tester` only: a phone, a desktop window and the web are to be checked in stage 5.

## Stage 1. Questions and notifications

**Questions.** A card in the feed, in the place and style of the permission card:

```
? How should the cart be stored?
  (•) drift            A table, survives a restart
  ( ) SharedPreferences   Simple, for a few items
  ( ) Other: [_______________________]
                               Skip   Answer ⏎
```

- One card holds all questions of the request (up to four). Several answers are checkboxes. A `preview` of
  an option is shown in monospace under it when the option is chosen.
- "Skip" declines: the agent goes on without an answer. Stop cancels.
- ↑ ↓ and 1–9 choose, Enter answers, Esc skips, unless the composer has text.
- The chat's status is the same as for a permission (`awaitingPermission`), and the sidebar shows it.
  After an answer the card stays with what was chosen. After a restart an open card is stale.
- The same card shows a form an MCP server asks for: text, number, yes/no and choice. A field it does not
  know makes it decline the request and say so. Only `form` is declared, not `url`.

**Notifications** when FAgent is not the active app: the agent finished, waits for a permission or an
answer, or failed. The title is the chat, the text the first line of the question or the state. A click
opens that chat. One switch in Settings → General, on by default. No sound for "finished".
macOS asks the user for permission at the first one. Where it refuses, the Dock icon bounces instead.

## Stage 2. Undo a turn

- FAgent takes a snapshot before and after each turn. It lies in the app's folder, not in the project.
- The card with the changed files gets **"Restore files to before this message"**. It takes back that turn
  and all later ones **of this chat**.
- First a list: which files come back, which are deleted (the turn created them). A file that changed after
  the chat's last turn is marked and **not selected**, so nobody's own edits are lost silently.
- "Undo" in the message after it brings the files back to how they were.
- The conversation stays. The agent learns of it with the next message: a note names the restored files.
- Not possible while an agent works in the project or files are unsaved.
- Limits, said in the interface where they matter: a git repository is needed; files in `.gitignore`,
  the database and commands with an effect outside the project do not come back.
- Snapshots are deleted with their chat and after 30 days.

Considered: Claude's own checkpoints (only for one client of the adapter, only Claude, and not what shell
commands changed) and `git stash` or hidden commits (touch the user's repository).

## Stage 3. Commit and pull request

In Changes, under the list of files:

- Checkboxes on the files, a message field and **Commit**. The files of this chat are selected; other
  changed files are listed below, not selected.
- **"Ask the agent"** instead sends the chat a prompt to write the message and commit.
- **Push** and **Create pull request** are separate buttons after the commit and show the branch and the
  remote first. A pull request uses `gh`; without it the button opens the compare page in the browser.
- On the main branch "Create pull request" first asks for a name of a new branch.
- Files like `.env`, keys and keystores are never selected by themselves and give a warning.
- Never: force push, amend, merge. The output of a failed hook is shown as it is.

## Stage 4. The chat

- **Subagents** (Claude): their calls fold into one row under the call that started them: name, state,
  number of steps; a click opens them. Works for old chats too when their journal has the field. For Codex
  the first step of the stage is to see what it sends.
- **"Send now"** on a queued message (Claude, Codex: shown when the agent declares steering): it goes into
  the running turn. A tooltip says that this interrupts the current answer. ⌘↵ still queues.
- **Suggestion** (Claude): the predicted next message in gray in an empty composer, Tab takes it. A
  switch in Settings.
- **Fork** in the chat's menu, when the agent declares it: a new chat with the same history, from its end.
  Not from the middle: the adapter documents that for one client only.

## Stage 5. Hands in the running app

New tools of the app's MCP server, debug mode only:

| Tool | Does |
| --- | --- |
| `ui_elements` | Lists what is on the screen: text, key, kind, place |
| `tap` | Taps an element from that list, or a point |
| `enter_text` | Types into a field |
| `scroll` | Scrolls until an element is seen, or by a distance |

- They work through the VM service: nothing is added to the user's app.
- **They ask for permission**, unlike the other tools of the app: a tap can buy or delete something on a
  real server. "Always" allows them for the chat. Today Claude may call the whole server without asking,
  so its list becomes one of single tools.
- The answer has the errors the app threw meanwhile, so that the agent sees what its tap broke.
- Where a platform cannot do it, the tool says so.

Considered: `flutter_driver` of the Dart MCP server (needs code in the user's `main.dart`) and the
accessibility API (macOS only, and a permission for the whole computer).

## Stage 6. A chat in its own copy

"In its own copy" next to the agent in a new chat: `git worktree add` with a branch `fagent/<name>`. The
Run tab, Code, Changes and the agent's tools then work on that copy.

This is the largest stage: running, the analysis server and the MCP tools are tied to a project, not to a
chat. It gets **its own design** when stages 1–5 are done. What is decided now: the copy is outside the
project's folder, git-ignored files listed in `.worktreeinclude` are copied, and a copy with uncommitted or
unmerged work is never deleted without asking.

## For every stage

Tests first; the full suite, `flutter analyze` and a check with the real agent before the commit; texts in
English and Russian; README and `docs/PLAN.md` updated. `docs/AI_INSTRUCTIONS.md` applies: questions, undo,
commit and pull request are features of their own.
