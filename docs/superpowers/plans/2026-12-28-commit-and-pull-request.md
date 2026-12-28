# Commit and pull request (stage 3)

**Goal:** commit, push and open a pull request from the Changes tab.

**Spec:** `docs/superpowers/specs/2026-12-28-claude-code-parity-design.md`, "Stage 3".

**Architecture:** `lib/git_changes/` reads the state of the repository, and each action is a feature of its
own: `lib/commit_creation/`, `lib/branch_push/`, `lib/pull_request/`. Actions run through `GitOperations`
(`lib/_core/git/`), which can be cancelled and is killed on quit. The window owns the controllers, so a
message being written and a running commit survive another tab.

## Global constraints

- Never: force push, amend, merge. Refspecs are explicit and without `+`.
- The output of git, `gh` and hooks is shown as it is, except that a password in a URL is removed.
- Files of the chat are selected; other files are not; files that look like secrets never are.
- What the user staged for other files stays staged. A commit that fails leaves the index as it was.
- No commit while an agent works in the folder, or while files are unsaved.
- A branch is pushed under its own name only, also when it follows another one (`feature` that tracks
  `origin/main` must not land in `main`).
- "Ask the agent" puts a draft into the chat, like everything else the panes hand over. The user sends it.

## Decisions

- `git commit --only` with the paths on standard input takes the files as they are on the disk. Untracked files
  get `add --intent-to-add` first, and lose it again when the commit fails.
- A rename staged by git is one row, and both of its names are committed.
- Remote: `branch.<name>.pushRemote`, `remote.pushDefault`, `branch.<name>.remote`, `origin`, the only one.
- A pull request goes to the remote `upstream` when there is one, else to the remote that is pushed to.
- `gh` is used when it is installed and signed in for the host. Otherwise the compare page of GitHub, GitLab or
  Bitbucket opens. An unknown host gets no pull request button.
- A new branch made from `main` leaves the commits on the local `main` too. The dialog says so.

## Tasks

- [ ] 1. `GitCommand` moves to `_core/git`; `GitOperations`: run, cancel, dispose, output without passwords.
- [ ] 2. `git_changes`: files (with the old name of a rename), branch, remote, commits to push, secrets.
- [ ] 3. `commit_creation`: repository and controller.
- [ ] 4. The list of Changes with checkboxes and other files; the commit panel; the draft for the agent.
- [ ] 5. `branch_push`: repository, controller, dialog.
- [ ] 6. `pull_request`: repository (`gh`, compare page, new branch), controller, dialog.
- [ ] 7. Review, full suite, build, README, `docs/PLAN.md`.

## Review focus

- Names git quotes or globs: `[id].dart`, spaces, Cyrillic, a leading `-` or `:`.
- A hook that fails, that changes files, or that never ends.
- A repository without a commit, without a remote, with a detached `HEAD`, in the middle of a merge.
- The project is a folder inside the repository, or a link to it.
- The chat or project is changed while a commit runs.
