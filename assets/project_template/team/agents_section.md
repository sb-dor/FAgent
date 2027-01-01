This project has a team of agents. How it works, and when a task is done: `docs/team.md`. Read it before you take a task.
The roles are in `.claude/agents/`:

<!-- if product-owner -->
- `product-owner` — requirements, the order of the tasks, accepting the result
<!-- end -->
<!-- if designer -->
- `designer` — mockups before the code of a changed screen
<!-- end -->
<!-- if developer -->
- `developer` — code and tests of one task
<!-- end -->
<!-- if code-reviewer -->
- `code-reviewer` — reads code that somebody else wrote
<!-- end -->
<!-- if tester -->
- `tester` — tries to break a finished task in the app
<!-- end -->

The main session hands out the work and checks what comes back. If you cannot start these agents, read the file of the role
and follow it yourself. If you are one of them, do your own part and start no others.
<!-- if notion -->

The tasks are on a board in Notion: how it is built and how to work with cards is in `docs/notion.md`. Read it before you
touch the board.
<!-- end -->
