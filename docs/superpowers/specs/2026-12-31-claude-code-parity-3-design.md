# Closer to Claude Code, part three

Date: 2026-12-31. The user asked for the night: "find what else can be taken from Claude Code … decide
yourself". Part one is `2026-12-28-claude-code-parity-design.md`, part two
`2026-12-31-claude-code-parity-2-design.md`. The decisions here are the assistant's; the user has not seen them.

**Goal:** a chat keeps what the user did in it, says that it has news, and can be searched, read closely and
taken out of the app.

| Stage | What | In Claude Code |
| --- | --- | --- |
| 1 | What is being typed stays with its chat | the prompt box of each session |
| 2 | A chat with news is marked in the sidebar | the unread mark of a session |
| 3 | Find in the chat, ⌘F | find in the transcript |
| 4 | The chat as Markdown | `/export`, `/copy` |
| 5 | How much the feed shows, ⌃O | view modes |

**Looked at and left out:** adding a folder to a chat (agents differ in what they do with it), archiving after a
merge (it would act on its own), a terminal, schedules, plugins, voice.

## Stage 1. Drafts

- Leaving a chat loses what stands in its message field today: text, images, files. Now each chat keeps its own.
- The text is kept in the database (`chat_drafts`) and is there after a restart. Images and files from outside
  the project live as long as the window: they can be large, and the files can be gone.
- It is written 400 ms after the last key and when the chat closes. A sent, queued or emptied message leaves none.
- What was typed before the kept text arrives wins; nothing the user types is replaced.
- A draft that cannot be written is a line in the log, not a message.

## Stage 2. News

- A chat whose agent finished, waits for an answer or stopped with a problem while another chat (or Skills or
  Settings) was open has a dot in the sidebar and a stronger title, until it is opened. It is kept over a restart.
- What the user did (Stop) is no news. A turn that a queued message follows at once is not over. These are the
  rules of the notifications, so both follow the same status changes.
- "Mark as unread" in the menu of a chat: a reminder to come back.
- A side chat marks the chat it is beside.

## Stage 3. Find

- ⌘F opens a bar over the feed: a field, "2 of 14", previous and next, close. Enter and ⇧Enter go on, Esc
  closes. In the code view ⌘F stays that of the editor.
- It looks through what the feed shows: messages of both sides, titles of tool calls, the plan. Not through
  thoughts and the output of tools, which are folded away.
- The search starts at the newest match and goes back in time. The feed scrolls to the row and marks it.
- Case does not matter, in any alphabet.

## Stage 4. Markdown

- "Copy as Markdown" and "Save as Markdown…" in the menu of a chat: the title, then the messages of both sides
  under headings, tool calls as one line each, the plan as a list with ticks. No thoughts, no output of tools, no
  diffs: a page to read or to send, not a backup.
- The paths of the project are written relative to it, so the home folder and its name do not leave with the text.
- Saving asks where; the name is that of the chat.

## Stage 5. How much the feed shows

- Three ways, for all chats, kept in the settings: **Normal** as now; **Everything**: reads are not grouped, tool
  calls, thoughts and subagents are open; **Only the answers**: messages, questions, permissions and problems, the
  calls between them in one line ("12 steps") that opens.
- ⌃O goes to the next; the choice is also in Settings beside the density of the feed.

## For every stage

Tests first, the full suite and `flutter analyze` before the end, texts in English and Russian, README and
`docs/PLAN.md` updated.
