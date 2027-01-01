# A team of agents and a Notion board: plan

> **For agentic workers:** use superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** the New project wizard offers a team of Claude Code agents and a Notion board, and writes their files.

**Spec:** `docs/superpowers/specs/2027-01-01-project-team-and-board-design.md`

**Architecture:** a pure `TeamChoice` holds the rules of the switches; `NewProjectRequest` carries the result; the texts
are assets in `assets/project_template/team/` with parts kept or dropped by a condition; the step `rules` of a creation
writes them; the finished screen and the draft of the new chat lead to the board.

## Global constraints

- Only an app gets the two switches. Both are off by default.
- Without the board no file of the team says Notion, card or board. No word of the app the texts come from.
- Colours from `context.colors`, texts in both arb files, tests first, small commits.

## Review focus

- The board turned on, off and on again; the last role taken off; another project type chosen after the team.
- A team without a tester or a reviewer: no link to, and no order for, a role that is not there.
- All built-in rules switched off: `AGENTS.md` and `CLAUDE.md` come from the team alone.
- The chat cannot be created, or another chat is opened first: the request for the board is not sent anywhere.

## Tasks

- [ ] **1. The choice.** `lib/project_creation/models/project_team.dart`: `enum TeamRole { productOwner, designer, developer,
  codeReviewer, tester }` with `fileName` and `needsBoard`; `TeamChoice` with `roles`, `board`, `team`, `isAvailable(role)`,
  `isLocked(role)`, `toggleTeam()`, `toggleBoard()`, `toggleRole(role)`. `NewProjectRequest.team` (`Set<TeamRole>`) and
  `notionBoard`. Test: `test/project_creation/team_choice_test.dart`.
- [ ] **2. The texts and their conditions.** `lib/project_creation/data/project_team_files.dart`: `teamText(template, roles:,
  board:, project:)` keeps or drops the lines between `<!-- if x -->` and `<!-- end -->` (`notion`, a role, `no-` before
  either); `teamFiles(roles:, board:)` maps the path in the project to the asset; `agentsMdWithSection` in
  `project_rules_files.dart` is shared with the rules. Test: `test/project_creation/project_team_files_test.dart`, over every
  combination of roles with the real assets.
- [ ] **3. Writing them.** The step `rules` of `ProjectCreationRepositoryImpl` writes the files after the rules and lists them.
- [ ] **4. The form.** The switches and the chips of the roles, both languages.
- [ ] **5. To the board.** `CreationNote.connectNotion` with the two commands to copy; `openCreatedProject(draft:)` with the
  request in the language of the app.
- [ ] **6. The end.** README, `docs/PLAN.md`, the full suite, a real project with the team, Claude Code names its roles.
