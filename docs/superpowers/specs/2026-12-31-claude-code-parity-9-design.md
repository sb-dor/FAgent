# Claude Code parity, part 9: how much was used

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

## Not taken

- The cost by day: agents report a running total for a chat, and an imported chat brings all of it on one day.
- Streaks and "favourite model".

## Checks

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README and
`docs/PLAN.md` updated.
