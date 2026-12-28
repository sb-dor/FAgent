# Agent questions and notifications (stage 1) Implementation Plan

**Goal:** the user answers an agent's question in a card of the feed, and macOS says when a chat finished,
waits or failed while FAgent is not the active app.

**Architecture:** `elicitation/create` goes the way of `session/request_permission`: raw params in the
journal, a wait in the same broker, a durable resolution, one item in the folded feed. The form is parsed
once by a pure model. Notifications are a small native channel; which moment is worth one is decided in Dart
from the status changes of the hub.

**Spec:** `docs/superpowers/specs/2026-12-28-claude-code-parity-design.md`, stage 1.

## Constraints

- Only `elicitation.form` is declared, never `url`. A form the app cannot show is declined and said so.
- Nothing is answered for the user. A request that cannot be saved is declined (as with a permission).
- A field marked secret is obscured on screen and never written to the journal.
- Texts in `intl_en.arb` and `intl_ru.arb`; colors from `context.colors`, radii from `AppRadius`.
- No new package: `UNUserNotificationCenter` is called from `macos/Runner/`.

## Review focus

- The question is withdrawn by the agent (Codex has a time limit) while the user types.
- Two requests wait at once: the keys answer the latest one only.
- The composer holds a draft: Enter, Esc, arrows and digits stay with the draft.
- A chat with queued messages: the end of each turn is not "finished".
- A notification is clicked for a chat that was deleted.

## Tasks

- [x] **1. The form.** `lib/_core/acp/question_form.dart`: `QuestionForm.parse(params)` →
  `QuestionForm(message, fields)` or `null`; `ChoiceField(key, title, options, multiple, noteKey, required)`,
  `TextField…`, `NumberField…`, `BooleanField…`. A free text beside a choice (`<key>_custom` of Claude, the
  `user_note` of Codex) becomes the note of the choice, not a field. Test: `test/_core/acp/question_form_test.dart`.
- [x] **2. The protocol.** `AgentConnection` declares the capability and hands the raw request to
  `onQuestion`; `AgentHub` journals `question_request` / `question_resolution`, waits in the broker, moves the
  status; `answerQuestion`, `skipQuestion`. The fake agent gets `question`. Tests: `agent_hub_question_test.dart`.
- [x] **3. The feed.** `QuestionItem` in `chat_item.dart`, fold with pending, answered, skipped, cancelled,
  stale and unsupported. Test: `chat_transcript_test.dart`.
- [x] **4. The card and the keys.** `lib/question_request/` (repository, controller, `QuestionDraft`,
  `QuestionCard`), wiring in the feed, the screen, the config and the composer. Tests: draft, card, composer.
- [x] **5. Notifications.** `lib/chat_notifications/` (repository, controller, listener),
  `macos/Runner/ChatNotifications.swift`, `AgentHub.statusChanges`, the switch in General.
- [ ] **6. Checks.** Full suite, analyze, macOS build of a copy, one real question from Claude, README, PLAN.md.
  Left: the real question (the sign-in of Claude Code on this Mac had expired) and a real notification.
