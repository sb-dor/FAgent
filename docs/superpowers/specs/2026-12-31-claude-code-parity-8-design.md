# Claude Code parity, part 8: names of chats, and the messages sent before

## Stage 1. The agent names the chat

Claude Code gives a session a short name a few seconds after its first message, Codex names its threads too. The
adapters send it (`session_info_update`, `title`), Flarness stores it and shows the first 60 characters of the message.

- The name of the agent replaces the one Flarness made of the first message, and an earlier name of the agent.
- A name the user gave stays, whatever the agent says. So does the name of a fork.
- Cut to 60 characters, as the automatic one. A chat that existed before gets its name when the agent sends it again,
  which it does after the chat is opened and continued.
- No new column: the journal says which names came from the first message and from the agent. Any other one is the
  user's.

## Stage 2. ⌃R finds a message sent before

↑ in the empty field goes through the messages of this chat one by one. ⌃R in the field opens a list over it with the
messages of all chats of the project, the latest first, each once.

- What stands in the field is what is looked for, every word of it, in any order, without regard to case; typing goes
  on narrowing the list.
- ↑ and ↓ move, ↵, Tab or a click puts the message into the field in place of what stands there. It is not sent.
- Esc or ⌃R again closes the list and leaves the field as it is.
- The list holds the latest 500 different messages. Texts only: images and files of a message do not come back.

## For every stage

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README and
`docs/PLAN.md` updated.
