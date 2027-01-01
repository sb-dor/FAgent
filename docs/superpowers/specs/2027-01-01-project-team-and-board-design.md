# A team of agents and a Notion board for a new project

## Why

The owner runs another app with five Claude Code subagents (product owner, designer, developer, code reviewer,
tester) and a board in Notion, both written down as files. A new project should be able to start with them: the
wizard asks, and whoever does not want them gets nothing extra.

## What the user sees

In **New project**, for an app, under the state management:

```
Team and process
[ ] Team of agents     5 roles for Claude Code in .claude/agents
[ ] Board in Notion    its description, and a chat that builds it
```

- Both switches are off by default and do not depend on each other. Other project types do not have them.
- The progress lists the files it wrote, in the step of the rules. They are in the first commit.
- With the board, the finished screen says that Claude Code needs Notion once, with two commands to copy:
  `claude mcp add --transport http --scope user notion https://mcp.notion.com/mcp` and `claude mcp login notion`.
- With the board and "Open a chat", the message field of the new chat holds a request to build the board. It is not
  sent: nothing reaches Notion before the user presses Enter. Without "Open a chat" the finished screen only names
  `docs/notion.md`.

## What a project gets

| Switch | Files |
|---|---|
| Team | `.claude/agents/{product-owner,designer,developer,code-reviewer,tester}.md`, `docs/team.md` |
| Board | `docs/notion.md` |
| Either | a section of its own in `AGENTS.md`, and the `@AGENTS.md` line of `CLAUDE.md` |

- `docs/team.md` is the short, general form of the process: who does what, the path of a task, when it is done, where
  remarks and bugs are written. It works without a board: a task then comes from the chat.
- The section in `AGENTS.md` has its own markers, beside the one of the rules, which is rewritten as a whole. It lists
  the roles and says that the main session hands out the work, and that an agent that cannot start them follows the
  file of the role itself.
- In a monorepo the files are at the root of the workspace.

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
- **The board is the work of the main session.** The owner's files say a subagent cannot see Notion; one without a `tools`
  line does get the MCP tools of the session. So they say: do not read or change the board, the task is in the prompt.
- **The board without the team**: `docs/notion.md` names the helpers as "if the project has them".

## Approaches

- *Built-in rules beside the others (`docs/rules/notion.md`)*: every project with the rules would get them, and the
  list says "read before writing code", which a board is not. Rejected: files of their own, written only when asked.
- *flarness builds the board itself*: it needs a Notion login of its own, and a program of several hundred lines that
  breaks when Notion changes. An agent with the description can ask, look and correct. Rejected.
- *The agent asks in the chat instead of switches*: nothing in the form, but the files then come after the first commit
  and depend on the agent. Rejected.

## Not taken

- Agents for Codex (`.codex/agents`, TOML) and Gemini: first see whether the team is used at all.
- Adding both to an existing project: the same writer can do it later.
- An English board.
- The owner's `docs/project-process.md` as it is: two thirds of it are about that app and its answers.

## Stages

1. **The team**: the texts, the writer, the switch.
2. **The board**: the description, the switch, the note with the commands, the request in the chat.
3. **A board built for real**: following `docs/notion.md` on a test page, and correcting the steps that turn out
   different. Only when the owner has named the place in Notion. Until then the description says that it was not yet
   run as a whole.

Tests first. They check: each combination of the switches and its files; both sections of `AGENTS.md` beside each other;
no link to a file the project does not get; no word of the other app in the texts; the request reaches the message
field and is not sent. Then a real project is created, and Claude Code, started in it once, has to name all five.
Texts in English and Russian; README and `docs/PLAN.md` updated.
