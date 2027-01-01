# Claude Code parity, part 7: the limit of the plan

## Why

A subscription has limits (five hours, a week). When one is reached the agent stops in the middle of its work, and
the chat shows an error with "Repeat". The user has to come back at the right time and send something. The agents
say when the limit ends: the Claude adapter sends `_meta["_claude/rateLimit"]` in a `usage_update`
(`status`, `resetsAt`, `rateLimitType`, `utilization`) and fails the turn with "You've hit your limit · resets 5am";
Codex fails it with `codexErrorInfo: usageLimitExceeded` and "try again at 3:05 PM".

## Stage 1. The chat goes on by itself

- A turn that failed because of a limit whose end is known shows when that is, with "Continue at 05:00" beside
  "Repeat". The time the agent reported wins over the one in the text of the error.
- The button puts "Continue where you stopped" as the first message into the queue of the chat, which is paused until
  then: the queue says when it goes on. Everything the queue can do stays: edit or remove the message, "Send next".
- A minute after the end of the limit the queue sends its first message, once. If the limit is still there the turn
  fails again and the user decides again: no loop.
- It works while flarness is open. The quit question counts the chat, as it does with every queue. The Mac stays awake
  while a chat waits for a limit that ends within six hours, under the same switch as for an agent that works; after
  a sleep it goes on at once.
- A turn of the user that ends well ends the wait, also one that still runs when the limit ends: there is nothing left
  to continue. When it fails after that time the message stays for the user, as it does when the chat cannot take it
  then (signed out, the agent did not start).
- Nothing is scheduled without a click.

## Stage 2. How much is left

- The details of the usage (the ring under the message field) show the limits the agent reported in this chat: which
  one, how much of it is used, when it starts again. Each only until it ends.

## Approaches

- *A timer of its own beside the queue*: a second thing that sends messages into a chat, with the same questions
  (the chat is deleted, the app quits, the user was faster). The queue has the answers already.
- *Repeating the message that failed*: the agent may have done half of it. Its session holds the message, "continue"
  is what a user types in the terminal.

## Not taken

- Asking for the limits when no agent works: there is no request for it in ACP, and the login of the agent is not ours.
- The time zone in the text of an error ("resets 5am (Asia/Dushanbe)"): it is that of the agent, which differs from
  the one of the Mac only when `TZ` is set for the shell. The report of the agent has no such question.
- Several tries: a chat that wakes up every few hours unasked spends the plan of the user.

## For every stage

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README and
`docs/PLAN.md` updated.
