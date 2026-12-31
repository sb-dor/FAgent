# Claude Code parity, part 9: how much was used, and a message put aside

Claude Code answers `/stats` with the tokens of each day. Flarness knows the tokens of every turn (they are in
the journal) and shows them for one turn and one chat only.

## The section "Usage" in Settings

- 7, 30 or 90 days up to today; 30 at first.
- The total of the period, how much of it was read from the cache, and the number of turns.
- A bar for each day with its date and numbers on hover. One series, one colour, no legend.
- The projects by their tokens, the largest first. A copy counts for its project.
- Days are those of the Mac's clock. A day without a turn has no bar.

## What counts

- The `usage` of each `turn_end` in the journal, as the agent reported it. An agent that reports nothing
  counts for nothing; the section says so.
- A chat that is a copy of another one holds the turns of the first too. They count once: the same moment and the
  same numbers are the same turn.
- A deleted chat takes its numbers with it; the section says so.

## A message put aside

- ⌃S takes what stands in the message field, with its images and files, out of it. A row above the field shows its
  beginning and a button that brings it back.
- It comes back by itself once another message was sent or queued and the field is empty. A command (`!`) is no
  message: its output needs the field.
- ⌃S with an empty field brings it back too. With something in the field the two change places, so nothing is lost.
- Right after it came back by itself Enter does nothing for 0.8 seconds, unless the text was changed: a second Enter was
  meant for the message before.
- ✎ on a queued message puts what stands in the field aside. With both places taken it stays in the queue.
- One for each chat. The text stays over a restart (`chat_drafts.aside`), images and files until the app closes, as
  for the draft itself.

## Not taken

- The cost by day: agents report a running total for a chat, and an imported chat brings all of it on one day.
- Streaks and "favourite model".

## Checks

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README and
`docs/PLAN.md` updated.
