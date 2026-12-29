# A chat in its own copy — Implementation Plan

> **For agentic workers:** executed in the session that wrote it (superpowers:executing-plans), test
> first, a commit per step that builds on its own.

**Goal:** a new chat can work in a git worktree of the project and bring its work back.

**Architecture:** a copy is a `projects` row with a parent. The run, the code, the tools and the agent's
folder are found by the project's id, so they work on the copy as they are. Three features make, merge
and remove it. The settings a copy shares with its project are read by `Project.settingsId`.

**Tech Stack:** Flutter, drift (schema 14), `control`, git 2.38 or newer for `merge-tree --write-tree`.

**Spec:** [the design](../specs/2026-12-29-chat-in-its-own-copy-design.md)

## Global Constraints

- Tests run against real git repositories in a temporary folder; never against the user's.
- Every visible text in `intl_en.arb` and `intl_ru.arb`. Colors from `context.colors`, radii from `AppRadius`.
- Nothing of the user's is lost: a failure while making a copy removes only what it made; a merge that
  cannot finish changes nothing; a removal compares what it finds with what the user was shown.
- Only branches named `fagent/…` are ever deleted.
- Commands that change a repository go through `GitOperations`, so closing the app ends them.

## Review Focus

1. A project in a subfolder of its repository, or reached through a symlink.
2. A first message in Russian, or of signs only: the branch still gets a valid name.
3. The agent checked out another branch, or no branch, in the copy.
4. The chat is closed, or another one opened, while its copy is being made.
5. The project was moved or deleted while a copy of it exists.

## Decisions the code asked for

- `LiveSession.cwd` changes in place (`AgentHub.moveTo`) instead of dropping the cached chat: nothing has
  to follow a new object, so a draft and an open view survive whatever is on screen.
- `Projects$CompletedState` keeps copies in a list of their own, so every screen that lists projects stays
  right without knowing about copies.
- An fvm project keeps its SDK link in `.fvm/`, which git ignores: the link is copied too, or the copy
  would have no Flutter.

---

### Task 1: The table and the model

**Files:** `lib/_core/database/{tables/projects_table,database,database.steps}.dart`,
`drift_schemas/drift_schema_v14.json`, `test/generated_migrations/`, `lib/projects/models/project.dart`,
`lib/projects/data/projects_repository.dart`, `lib/projects/controller/projects_controller.dart`,
`lib/project_trust/data/project_trust_repository.dart`, `lib/_core/database/project_settings.dart`.

**Produces:** `Project.parentId`, `.branch`, `.baseCommit`, `.isCopy`, `.settingsId`;
`Projects$CompletedState(projects, {copies})`; `Future<int> settingsProjectId(AppDatabase, int)`.

- [x] Migration 13 → 14 keeps projects, with `parent_id`, `branch`, `base_commit` null.
- [x] Deleting a project deletes its copies and their chats.
- [x] A copy has the trust and the `rulesOffered` of its parent, whenever they change; `trust` and
      `markRulesOffered` of a copy write the parent.
- [x] The state keeps projects and copies apart.

### Task 2: Moving a chat that has not started

**Files:** `lib/_core/acp/{live_session,agent_hub}.dart`, `test/_core/acp/`.

**Produces:** `Future<bool> AgentHub.moveTo(int sessionId, String folder)`: `false` once the chat has an
agent session or is starting one.

- [x] After it, the first prompt opens `session/new` with the new `cwd`; a started chat stays.

### Task 3: Making a copy

**Files:** `lib/project_copy/data/{project_copy_repository,copied_files,branch_name}.dart`,
`lib/project_copy/controller/project_copy_controller.dart`, tests beside them.

**Produces:**

```dart
typedef MadeCopy = ({int projectId, String? warning});

abstract interface class IProjectCopyRepository {
  Future<MadeCopy> make(int sessionId);
  Future<void> leave(int sessionId);
  Future<void> nameBranch(int projectId, String message);
}
String? branchWords(String message); // 'Экран корзины!' → 'ekran-korziny'
```

- [x] A copy at the last commit on `fagent/chat-1`; the project's uncommitted files stay behind.
- [x] Generated `.dart` files, `.claude/settings.local.json`, the fvm link and the files of
      `.worktreeinclude` come along; `build/`, `.dart_tool/` and files that are not ignored do not.
- [x] A project in a subfolder; a taken number and a taken branch; no git; no commit.
- [x] git fails → no folder, no branch, no row, the chat stays. `pub get` fails → the copy stays, with a
      warning.
- [x] `run_configs` rows are copied.
- [x] `leave` puts the chat back and removes a copy with nothing in it; with another chat the copy stays, and
      with work in it nothing changes and the chat says why.
- [x] `nameBranch` renames once, adds a number to a taken name, and does nothing without words.
- [x] The controller knows every chat it works for (`working`) and reports each end.

### Task 4: The chip

**Files:** `lib/project_copy/widgets/project_copy_chip.dart`, `lib/session_config/widgets/composer_toolbar.dart`,
`lib/chat/widgets/{chat_config_widget,chat_screen}.dart`, `lib/chat/controller/unsaved_files_gate.dart`,
`lib/workspace/widgets/{workspace_config_widget,workspace_chat_area}.dart`,
`lib/workspace/widgets/controllers/workspace_data_controller.dart`, `lib/initialization/`.

**Produces:** `WorkspaceDataController.moveSelection(int projectId)`: another project, the same chat.

- [x] The menu, its grey row without git or a commit, the count of uncommitted files; only the branch
      once the chat has started.
- [x] The selection follows its chat into the copy with the draft kept.
- [x] Send waits for the copy, then names the branch, then sends.

### Task 5: The window around a copy

**Files:** `lib/workspace/widgets/*`, `lib/skills/widgets/skills_config_widget.dart`,
`lib/session_context/data/session_context_repository.dart`, `lib/app_mcp_tools/data/skill_tools.dart`,
`lib/app_run/controller/run_controller.dart`.

- [x] The chat stays in its project's group with a branch icon; the title is `chat · project · branch`.
- [x] `⌘N` and the name in the sidebar go to the project; a fork stays in the copy.
- [x] Skills, MCP servers and the rules offer are the project's; the device is the project's at first.
- [x] A branch the agent changed is shown.

### Task 6: Merge

**Files:** `lib/project_copy_merge/{data,controller,models,widgets}/`, `lib/changes_pane/widgets/*`.

**Produces:**

```dart
abstract interface class IProjectCopyMergeRepository {
  Future<CopyMerge> look(int copyId);
  Future<void> merge(int copyId, CopyMerge seen);
}
```

`CopyMerge`: `branch`, `into`, `head`, `intoHead`, `subjects`, `count`, `uncommitted`, `conflicts`, `inTheWay`.

- [x] Merges into the checked-out branch, beside unrelated uncommitted changes.
- [x] Conflicts and files in the way are named and nothing changes; a moved branch, a busy agent and unsaved
      files refuse.
- [x] The bar above the files, the question, the draft for the agent.

### Task 7: Removal

**Files:** `lib/project_copy_deletion/{data,controller,models,widgets}/`, `workspace_config_widget.dart`,
`lib/chat/widgets/chat_screen.dart`.

**Produces:**

```dart
abstract interface class IProjectCopyDeletionRepository {
  Future<Map<int, CopyContents>> look(int projectId); // the copy, or all copies of a project
  Future<void> delete(int projectId, Map<int, CopyContents> seen);
}
```

`CopyContents`: `branch`, `head`, `uncommitted`, `ownCommits`, `chats`, `isGone`, `isUnreadable`.

- [x] Each row of the table in the spec, detached commits included (they get a branch).
- [x] New work since the question → nothing is deleted and it asks again.
- [x] The app stops first; a busy agent refuses.
- [x] Removing the project asks about its copies.
- [x] A copy without its folder: "The copy is gone", readable, no composer, can be deleted.

### Task 8: New projects and the docs

- [x] `.worktreeinclude` in the template; README, `docs/PLAN.md`, the spec's status.

### Task 9: The end

- [x] The full suite, `flutter analyze`, format, a review by a fresh agent, and the check with a real
      agent: two chats of one project, one in a copy, both running, then the merge.
