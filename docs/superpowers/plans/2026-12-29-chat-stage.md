# The chat (stage 4)

**Goal:** subagents as one row, "Send now" for a queued message, the suggested next message, a fork of a chat.

**Spec:** `docs/superpowers/specs/2026-12-28-claude-code-parity-design.md`, "Stage 4".

**Architecture:** the hub gets two calls, `steer` and `fork`, and keeps the suggestion as state of the live
session. Subagents need no new data: their calls are in the journal with the id of the call that started them,
so the feed groups them when it is folded. The fork is a feature of its own, `lib/chat_fork/`.

## What the adapters do (read in claude-agent-acp 0.96.0 and codex-acp 2.5.0)

- **Subagents.** Claude: each call of a subagent has `_meta.claudeCode.parentToolUseId`, the `toolCallId` of the
  call that started it. Its text is not sent. Codex: a client that does not declare `subagents` gets only rows
  such as "Start subagent <name>", no calls of the subagent, so there is nothing to group.
- **Steering.** Declared in `_meta.steering.supported` of the `initialize` result, beside `agentCapabilities`.
  `_session/steering` with `_meta.steering.idleBehavior: promptRequired` answers `injected`, or
  `promptRequired` when no turn runs, and then nothing was sent. The message is not echoed.
- **Suggestions.** `session_info_update` has them for JetBrains AIR only. Every other client asks for the raw
  message with `_meta.claudeCode.emitRawSDKMessages: [{type: prompt_suggestion}]` and gets it as
  `_claude/sdkMessage`. `options.promptSuggestions: false` stops Claude from making them.
- **Fork.** `agentCapabilities.sessionCapabilities.fork`; `session/fork` answers like `session/new`. Without the
  `_meta` of AIR it copies the whole history.

## Decisions

- A permission request of a subagent stays in the chat while it waits. Once answered it moves into the group.
- The group counts the calls of nested subagents too. It runs while its own call or one inside it runs.
- A steered message is journaled as a prompt after the agent took it. One that was not taken goes back to the
  front of the queue and is sent when the turn ends.
- The suggestion is never journaled. A new prompt, and any work of the agent after it, clears it.
- The switch is on by default, as in Claude Code. Off also stops Claude from making suggestions.
- A fork copies the journal. The files of its copied turns cannot be restored from it: their snapshots belong to
  the first chat. It takes over the model and the mode of an open chat, except `bypassPermissions`.
- A chat whose agent works cannot be forked. A chat without a message has no "Fork".

## Tasks

- [ ] 1. `parentToolCallId` of a call; text around calls of a subagent stays one message.
- [ ] 2. `groupFeed`: `SubagentEntry`, nested; the row in the feed.
- [ ] 3. `AgentHub.steer`, `canSteer`.
- [ ] 4. The queue: `sendNow`; the button and its tooltip.
- [ ] 5. The setting; `_meta` of the session; the suggestion in the live session and in the chat.
- [ ] 6. The composer: gray text, Tab.
- [ ] 7. `AgentHub.fork`; `canFork` of an agent.
- [ ] 8. `lib/chat_fork/`; "Fork" in the chat's menu.
- [ ] 9. Review, full suite, build, README, `docs/PLAN.md`.

## Review focus

- A subagent in the background: its calls come between the chunks of one message, and after the turn.
- A journal without the parent call, or with a call that is its own parent.
- Stop, the end of the turn, or the end of the agent while "Send now" is on its way.
- A suggestion that comes after the next prompt was sent.
- A fork that fails half way leaves no chat behind.
