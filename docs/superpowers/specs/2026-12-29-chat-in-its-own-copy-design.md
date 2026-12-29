# A chat in its own copy of the project

Stage 6 of [What FAgent takes over from Claude Code](2026-12-28-claude-code-parity-design.md).
Status: approved on 2026-12-29 and built.

## Why

Two agents in one folder overwrite each other's files, and the user cannot try an idea without
stopping their own work. A chat in its own copy works on a branch in another folder: its files, its
running app and its commits do not touch the project until the user merges them.

**Goals**

- One click in a new chat gives it a copy that compiles, in seconds.
- Changes, Code, Run and the agent's tools work on the copy while that chat is open.
- The work comes back with one button, or as a pull request.
- No work is lost: not the user's in the project, not the agent's in the copy.

**Not in this stage:** copies on another machine, a copy per turn, moving a chat that already has
messages into a copy or out of it, resolving conflicts in the app, copies of a project without git.

## Checked on 2026-12-29

In a throwaway clone of this repository, git 2.54, macOS:

- `git worktree add` takes 0.16 s. Copying the 71 generated `.dart` files git ignores takes 0.3 s and
  `flutter pub get` 2 s. `flutter analyze` of the copy is then clean, without `build_runner`.
- The copy is 17 MB. Its own `build/` comes with the first run: 750 MB in the project today.
- `git merge` into a project with uncommitted changes works when they are in other files. When they are
  in the same file git refuses and leaves everything as it was.
- `git merge-tree --write-tree` names the files in conflict and touches nothing.
- After `git worktree remove` the branch and its commits are still in the repository. `git branch -d`
  refuses one that is not merged.

In the code: the run, its logs, the widget picker, the Code view with its analysis, the MCP tools, the
skills and the agent's folder are all found by the **id of the project**, and several projects can run
at once already.

## Approaches

1. **A copy is a project of its own with a parent (chosen).** `projects` gets a parent and a branch; a
   chat in a copy belongs to the copy's row. Everything found by a project's id works on the copy as it
   is. The price: the places that list projects or keep their settings must know about the parent.
2. **A folder on the chat.** Closer to the words "a chat in a copy", but the run, the logs, the code and
   the tools would all have to be found by chat instead of by project (80 files of `lib/` name a
   project's id), and two chats could not share a copy.
3. **Only the agent works in the copy.** The smallest change, but Run would start the project's code and
   Changes would show the project's files: the user would look at the wrong app.

## What the user sees

**Starting.** A chip next to the agent, while the chat has no messages:

```
＋   🤖 Claude   🗂 In the project ▾   ✨ Opus   🛡 Ask
                 ┌────────────────────────────────────────┐
                 │ ✓ In the project                       │
                 │   In its own copy                      │
                 │   A branch from main, in another folder │
                 └────────────────────────────────────────┘
```

- Choosing the copy makes it at once; the chip shows the progress and Send waits. The chat, its draft
  and its agent stay.
- The copy starts from the last **commit** of the project. With uncommitted changes the menu says:
  "3 uncommitted files stay in the project".
- Choosing "In the project" again removes the copy, which has nothing in it yet.
- After the first message the chip only shows the branch, like the agent's.
- Without git, or without a commit, the row is grey and says why.

**Working.** The chat stays in its project's group in the sidebar, with a small branch icon. While it is
open, Changes, Code and Run are the copy's, and the title bar shows the project and the branch. `⌘N`
starts a chat in the project; a fork of the chat works in the same copy.

**Bringing it back.** Above the files in Changes:

```
fagent/cart-screen → main        2 commits          [ Merge into main ]
```

- Commit, push and pull request work as they do now, on the copy's branch.
- "Merge into main" merges into the branch that is checked out in the project. It asks first and names
  the branch and the number of commits. Uncommitted files of the copy must be committed first.
- With a conflict nothing is changed. The app names the files and offers to put "merge `main` into this
  branch and resolve the conflicts" into the chat's draft.
- When the project has uncommitted changes in the same files, or an agent works there, it says so and
  changes nothing.

**Deleting.** The copy goes with its last chat:

| The copy has | What happens |
| --- | --- |
| Nothing of its own | It is removed; the chat's usual question is enough |
| Commits that are merged or pushed | The same |
| Commits that are nowhere else | The question says so, and that the **branch stays** in the repository |
| Uncommitted files | The question names their number: "Delete with the changes" or "Cancel" |

Removing the project from FAgent asks about its copies the same way. A copy whose folder was deleted by
hand opens with "The copy is gone" and can only be read or deleted. An app that runs from the copy is
stopped first; while its agent works, nothing is deleted.

## How it is built

**Data.** Schema 14: `projects.parent_id` (null for a project, deleted with it), `projects.branch` and
`projects.base_commit`. A chat moves into the copy by its `project_id`, only while it has no agent
session. The hub then drops the cached chat, as it does when the agent of an empty chat is changed.

**Whose settings.** Skills, MCP servers, the rules offer and the trust are the **parent's**: they are read
and changed there, so a switch counts for both. The run arguments, the chosen app and the device are
copied when the copy is made and are the copy's own after that. Open files are the copy's own.

**Where.** `~/.fagent/copies/<project>-<id>/<number>`. Not in Application Support: a space in the path can
break Xcode and Gradle scripts. When the project is a folder inside a repository, the whole repository is
copied and the project is the same folder in it.

**Making it**, in this order: `git worktree add -b`, the ignored files, submodules if there are any,
`flutter pub get`. If git fails, everything made is removed and the chat stays in the project. If only
`pub get` fails, the copy stays and the chat shows what it said.

**Which ignored files.** Always the generated `.dart` files outside `build/` and `.dart_tool/`, and
`.claude/settings.local.json`. Beyond them, the files that match `.worktreeinclude` in the project's root
(the syntax of `.gitignore`, the same file Claude Code reads) **and** are ignored by git. New projects get
a `.worktreeinclude` with `.env`, `config/*.local.json` and `key.properties`. Files are cloned (`cp -c`),
so they take no room until they change.

**The branch.** `fagent/chat-<number>` when it is made, and `fagent/<words of the first message>` before
the agent starts, in Latin letters. A name that is taken gets a number.

**Features** by `docs/AI_INSTRUCTIONS.md`: `lib/project_copy/` makes a copy, `lib/project_copy_merge/`
brings it back, `lib/project_copy_deletion/` removes it. Each has its own state, so each has its own
controller.

**Limits to say in the README.** The first run in a copy builds from nothing and takes the room of one
more `build/`. Both apps have the same application ID: on a phone the copy's app replaces the
project's.

## Order of work

1. The table, making a copy, the chip.
2. The sidebar, the title bar, and the parent's settings.
3. Merge into the project's branch.
4. Deleting, a copy that is gone, removing the project.
5. `.worktreeinclude` in new projects, README, `docs/PLAN.md`.

Each part is tested against real git repositories in a temporary folder. At the end, a check with a real
agent: two chats of one project, one in a copy, both running, then the merge.
