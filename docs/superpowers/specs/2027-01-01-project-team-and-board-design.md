# A team of agents and a Notion board for a new project

## Why

The owner runs another app with five Claude Code subagents (product owner, designer, developer, code reviewer,
tester) and a board in Notion, both written down as files. A new project should be able to start with them: the
wizard asks, and whoever does not want them gets nothing extra.

## What the user sees

In **New project**, for an app, under the state management. Both switches are off by default.

```
Only the team                                 With Notion
[x] Team of agents                            [x] Team of agents        (locked on)
    [x] Developer                                 [x] Product owner     (locked on)
    [x] Code reviewer                             [x] Designer
    [x] Tester                                    [x] Developer
    [ ] Product owner   needs Notion              [x] Code reviewer
    [ ] Designer        needs Notion              [x] Tester
[ ] Board in Notion                           [x] Board in Notion
```

- Turning the team on selects the developer, the code reviewer and the tester: what one person needs to build something.
  Each can be taken off; taking off the last one turns the team off. The product owner and the designer are seen but
  cannot be chosen, and say why.
- Turning the board on turns the team on and selects all five. The product owner stays on and cannot be taken off,
  because somebody has to keep the board; the other four can.
- Turning the board off brings back the choice there was without it.
- Other project types do not have the two switches.
- The progress lists the files it wrote, in the step of the rules. They are in the first commit.
- With the board, the finished screen says that Claude Code needs Notion once, with two commands to copy:
  `claude mcp add --transport http --scope user notion https://mcp.notion.com/mcp` and `claude mcp login notion`.
- With the board and "Open a chat", the message field of the new chat holds a request to build the board. It is not
  sent: nothing reaches Notion before the user presses Enter. Without "Open a chat" the finished screen only names
  `docs/notion.md`.

## What a project gets

| Choice | Files |
|---|---|
| Team | `.claude/agents/<role>.md` for each chosen role, `docs/team.md` |
| Team with the board | the same in the form for the board, and `docs/notion.md` |
| Either | a section of its own in `AGENTS.md`, and the `@AGENTS.md` line of `CLAUDE.md` |

- `docs/team.md` is the short, general form of the process: who does what, the path of a task, when it is done, where
  remarks and bugs are written. It names only the roles the project has; the work of a missing one is done by the main
  session, except that nobody reviews or tests code they wrote without saying so.
- The section in `AGENTS.md` has its own markers, beside the one of the rules, which is rewritten as a whole. It lists
  the roles and says that the main session hands out the work, and that an agent that cannot start them follows the
  file of the role itself.
- In a monorepo the files are at the root of the workspace.

## With the board and without it

A role is one text with one part that differs: where the task comes from and where the result goes.

| | Without Notion | With Notion |
|---|---|---|
| The task | is in the prompt, with its criteria | the agent opens its card, by the number in the prompt |
| Questions, remarks, bugs | in the report to the main session; for a pull request, its text | in the discussion of the card, beginning with the role: "Tester:" |
| Status | there is none | each moves the card through its own stage: the developer to review, the reviewer to testing or back; the tester writes "ready" and leaves it there, or sends it back |
| Requirements | the user and the main session write them in the chat | the product owner writes them in a card and keeps the Product board |
| "Done", merging | the owner says so | the owner says so, then the main session sets it |

- Without Notion no file of the team, and not its section in `AGENTS.md`, mentions Notion, cards or boards.
- With Notion, an agent that has no Notion tools (not connected, not signed in) says so and gives its text to the main
  session. It does not pretend to have written it.
- The roles that only read code (product owner, code reviewer) get `disallowedTools` for writing files in place of a list
  of `tools`: such a list would take the Notion tools away too, and their names depend on how Notion was connected.

## The texts

Made from the owner's files, with these changes:

- **Nothing of that app**: no names of people, books, voices, app ids, its design document or its milestones. "The owner"
  and "the user of the app" instead; the name of the new project is put in. What the app is for, the agents read in
  the README and `docs/`. These texts become public with flarness.
- **English**, as the other files of a project. An agent reports in the language the user writes in.
- **The board stays Russian**: its fields, statuses and filters belong together. `docs/notion.md` says so in its first
  lines, and the request in the chat asks the user for the prefix of the cards, the place, the people and the milestones.
- **One branch**: a task has a branch of its own and a pull request into `main`. The tester checks the branch of the task.
  Nobody merges or pushes to `main` without the owner. `staging` is gone.
- **Files a project may not have** (`packages/ui`, `CHANGELOG.md`, `docs/rules`, `.maestro/`) are named as "if there is".

## Approaches

- *Built-in rules beside the others (`docs/rules/notion.md`)*: every project with the rules would get them, and the
  list says "read before writing code", which a board is not. Rejected: files of their own, written only when asked.
- *flarness builds the board itself*: it needs a Notion login of its own, and a program of several hundred lines that
  breaks when Notion changes. An agent with the description can ask, look and correct. Rejected.
- *Only the main session writes to the board, as in the owner's app*: fewer questions for permission, but the agents then
  do not work with Notion, they are told about it. The owner decided otherwise.
- *The agent asks in the chat instead of switches*: nothing in the form, but the files then come after the first commit
  and depend on the agent. Rejected.

## Not taken

- Agents for Codex (`.codex/agents`, TOML) and Gemini: first see whether the team is used at all.
- Adding both to an existing project: the same writer can do it later.
- An English board.
- The owner's `docs/project-process.md` as it is: two thirds of it are about that app and its answers.

## Stages

1. **The team without Notion**: three roles, `docs/team.md`, the writer, the switch and the choice of roles.
2. **The board**: the product owner and the designer, the form for the board of all five, the description, the switch, the
   note with the commands, the request in the chat.
3. **A board built for real**: following `docs/notion.md` on a test page, one card moved by the agents, and correcting
   the steps that turn out different. Only when the owner has named the place in Notion. Until then the description says
   that it was not yet run as a whole.

Tests first. They check: the rules of the switches above; each combination of roles and its files; no "Notion" in the
files of a team without it; both sections of `AGENTS.md` beside each other; no link to a file the project does not get;
no word of the other app in the texts; the request reaches the message field and is not sent. Then a real project is
created, and Claude Code, started in it once, has to name the chosen roles. Texts in English and Russian; README and
`docs/PLAN.md` updated.
