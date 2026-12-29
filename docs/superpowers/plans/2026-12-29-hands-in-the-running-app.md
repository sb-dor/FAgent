# Hands in the running app (stage 5)

**Goal:** the agent sees what is on the screen of the running app and taps, types and scrolls in it.

**Spec:** `docs/superpowers/specs/2026-12-28-claude-code-parity-design.md`, "Stage 5".

**Architecture:** a feature `lib/app_hands/`. `AppHandsClient` evaluates code in the app over its VM service,
`AppHandsRepository` follows the run of a project and keeps the ids of its elements, four tools in
`lib/app_mcp_tools/data/hands_tools.dart` answer the agent. The hub asks the user before `tap`, `enter_text` and
`scroll`.

## What a trial app showed

Tried on `flutter-tester`, in Chrome, in a macOS window, on the Android emulator and the iOS simulator:
listing, typing, scrolling, tapping, a dialog, an error in a callback. All five behave the same.

- The code is evaluated in `package:flutter/src/widgets/editable_text.dart`: that library sees the elements, the
  gestures, the fields and the scroll positions. The inspector service comes in through `scope`.
- The work runs in a microtask after a forced frame. There it is in the app's own zone, between two frames, and
  also runs when nothing moves on the screen.
- The answer is an event (`postEvent`), not the result of the evaluation: that one is cut when it is long.
- **No frame of ours may be on the stack** when the app's callbacks run: an `Eval` frame breaks the parser of
  Flutter's own error report. Gestures and keys are therefore sent by framework tear-offs in futures.
- **Text of the agent never goes into the code as a literal**: a `$` in it would run. It goes as char codes.

## Decisions

- `ui_elements` only looks, like `screenshot`: it does not ask. The other three ask.
- "Always" lasts for the chat and covers all three. FAgent remembers it, not the agent: Claude would write a rule
  for the whole project. It is kept in memory, and a fork does not take it over.
- The card says what is tapped, in words FAgent looked up itself: `e17` tells the user nothing, and the agent's
  own words could be wrong.
- Ids (`e17`) are never used twice. The ids of an earlier list, and of the app before a hot restart, are refused.
- The value of a hidden field (a password) is never given, only its length.
- Out of the list: what a dialog or a newer page covers, and what is off the stage.
- After an action the tool waits until the app is still, 2 s at most, and adds the errors logged since.

## Review focus

- Text with `$`, quotes, line breaks and emoji is typed as it is.
- An app paused at a breakpoint, hung or in the background: an error in seconds, not a hang.
- A hot restart, a stop or another run between two calls.
- Two calls at the same time: one after the other.
- A server that is not FAgent's but calls its tool `tap`: never allowed by "Always".

## Tasks

- [ ] 1. `AppHandsClient`: finds the isolate, evaluates, takes the answer, times out, says "paused".
- [ ] 2. The code that lists the screen; `UiElement`, `AppScreen`.
- [ ] 3. The code that taps, types and scrolls.
- [ ] 4. `AppHandsRepository`: one client per project, ids, one action at a time, waiting until the app is still.
- [ ] 5. The four tools, with the errors since; wiring; `appMcpInstructions`.
- [ ] 6. Claude's allowed list has single tools; Codex's hand tools are no longer allowed by the app.
- [ ] 7. "Always" for the chat; the card names the element, in English and Russian.
- [ ] 8. Checks on a real app (`flutter-tester`, opt-in test) and with the real Codex; README, `docs/PLAN.md`.
