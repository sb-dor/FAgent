# How the team works

{{project}} is built by its owner with the help of agents. This file says who does what and how a task goes from an idea to
`main`. It is for people and for agents.

## Who does what

| Who | What they do | What they do not do |
|---|---|---|
| The owner | Says what the app should be, has the last word, tests on real phones, keeps the keys and the accounts | |
| The main session of Claude Code | Talks with the owner, hands out the work, checks what comes back, opens pull requests | Does not merge without the owner's word |
<!-- if product-owner -->
| `product-owner` | Writes requirements, orders the tasks, accepts the result | Does not say how to write code |
<!-- end -->
<!-- if designer -->
| `designer` | Draws the screens before the code, compares the finished ones | Does not change the code |
<!-- end -->
<!-- if developer -->
| `developer` | Sizes tasks, writes code and tests, tries the result in the app | Does not review or test its own code |
<!-- end -->
<!-- if code-reviewer -->
| `code-reviewer` | Looks for mistakes in the code of somebody else | Fixes nothing |
<!-- end -->
<!-- if tester -->
| `tester` | Looks for bugs in the app | Fixes nothing |
<!-- end -->

The roles are files in `.claude/agents/`. Change them as the project grows. An agent remembers nothing of its earlier work
<!-- if notion -->
and finds its task on the board: the main session gives it the number and the link of the card, the branch, what it asks for,
and the remarks of a review or the pull request where they stand.
<!-- end -->
<!-- if no-notion -->
and knows only its prompt: the main session gives it the task, the criteria, the branch and the earlier remarks.
<!-- end -->

Work of a role that is not in the table is done by the main session. It says so in its report when it reviewed or tested
code that it wrote itself.

An agent that cannot start subagents takes the roles one after another: it reads the file of a role and does what it says.

## The path of a task

<!-- if notion -->
The board is in Notion. Its levels, statuses and fields are in `docs/notion.md`.

1. **The idea** becomes a card. The owner says whether it is wanted.
2. **The requirements**: what must come out of it and how it is checked, in a card under it.
<!-- end -->
<!-- if no-notion -->
1. **The idea**: the owner says in the chat what is wanted.
2. **The criteria**: the main session writes down what must come out of it and how it is checked, and asks what is unclear.
   A large task is split.
<!-- end -->
<!-- if designer -->
   When the task changes a screen, `designer` draws it first and the owner chooses.
<!-- end -->
3. **The code**: a branch of its own, tests first, small commits.
4. **The review**: somebody who did not write the code reads it. What it finds goes back, then it is read again.
5. **The test**: somebody who did not write the code tries it in the app, and tries to break it. A bug goes back, then the
   review and the test come again.
<!-- if product-owner -->
   Then `product-owner` compares the result with the criteria. What is not met goes back to the developer.
<!-- end -->
6. **Done**: the owner says to merge, and the branch goes into `main` through a pull request or a merge. The owner has the
   last word, whatever the others said.

Without a git repository there are no branches to review: make one first, with `git init` and a first commit.

A small thing (a text, a colour, one line) goes straight from the idea to the code and to the owner.

## When a task is done

- `flutter analyze` has no remarks and all tests pass.
- A fixed bug has a test that failed before the fix.
- Whoever wrote the code went through the task in the app and says on which device.
- The review and the test have nothing open, or the owner decided to leave it.
- The documents, and `CHANGELOG.md` if there is one, changed together with the code.
- What only a real phone shows (sound, camera, background work, calls) was tried on one, or the report says that it was not.
- The owner said to merge, and the code is in `main`.

## Where things are written

| What | Where |
|---|---|
<!-- if notion -->
| Talk about the task, bugs, the result | The card, each comment beginning with the role |
| Remarks about lines of code | The pull request; their outcome goes into the card in one line |
<!-- end -->
<!-- if no-notion -->
| Remarks about lines of code | The pull request, or the report when there is none |
| Bugs, the result of a test | The report to the main session, which tells the owner |
<!-- end -->
| How something works | `docs/`, changed together with the code |

Remarks and bugs have numbers, and the answer stands under the same number. No personal data, keys or paths of a computer
in any of these places. A bug that was there before the task is a task of its own and does not hold it up.
