<h1 align="center">flarness</h1>

<p align="center">
  <b>Flutter + harness</b>: a desktop workspace for Flutter development with AI coding agents.<br>
  Chat with Claude Code, Codex or Gemini CLI, run your app with hot reload, point at a widget,
  read and edit the code — in one window, with Flutter knowledge built in.
</p>

<p align="center">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
  <img alt="Flutter 3.47+" src="https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter">
  <img alt="macOS" src="https://img.shields.io/badge/platform-macOS-lightgrey?logo=apple">
  <a href="https://agentclientprotocol.com"><img alt="Agent Client Protocol" src="https://img.shields.io/badge/agents-ACP-6f42c1"></a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/chat-dark.png">
  <img alt="A chat with the agent: the project sidebar, the conversation with tool calls and the plan, and the Changes pane with a diff" src="docs/images/chat.png">
</picture>

## Quick start

On macOS with Flutter 3.47+ and Node.js 22+ (20+ is enough for Codex alone):

```bash
git clone https://github.com/sb-dor/flarness.git && cd flarness
flutter pub get && dart run build_runner build --delete-conflicting-outputs
flutter run -d macos
```

Then, in the app:

1. **Settings → Agents**: **Sign in** to Claude Code, Codex or Gemini CLI with your own subscription
   or API key. The first start downloads the agent's adapter with `npx`, which takes a minute.
2. **Open project** with a Flutter project's folder, or make one with **New project**.
3. Ask the agent in the chat. **Run** starts your app; the agent sees its logs and errors and can
   hot reload it.

## What it is

flarness is an open-source Flutter desktop app. It does not ship its own AI: it drives the coding
agents you already use over the [Agent Client Protocol](https://agentclientprotocol.com) (ACP), with
your own subscription or API key, and gives them what a Flutter project needs:

- **the running app** — the agent can read its logs and runtime errors, hot reload, hot restart, take
  screenshots, and tap, type and scroll in it through the app's own MCP server;
- **the Dart tooling** — the [Dart MCP server](https://dart.dev/tools/mcp-server) (analyzer, pub.dev
  search, widget inspector) is connected to every session;
- **Flutter rules** — 19 built-in rule files on architecture, state, data, widgets, tests and tooling,
  written into each project's `docs/rules/`, so the agent builds features the same way every time.

> **Status:** in active development, macOS first. Everything below works today; signed builds and
> CI come with the first release (see [Roadmap](#roadmap)).

## Thanks

To the [Flutter 🎯 Dart](https://t.me/ru_dart) community, whose discussions became the rules, and
to [Michael Lazebny](https://lazebny.io) and [PlugFox](https://plugfox.dev) for their articles and
templates.

The built-in snippets are based on two extensions for Visual Studio Code, both under the MIT licence:
[Flutter Snippets](https://marketplace.visualstudio.com/items?itemName=alexisvt.flutter-snippets) by
alexisvt ([notice](assets/snippets/LICENSE-flutter-snippets.txt)) and
[Flutter Plus](https://marketplace.visualstudio.com/items?itemName=plugfox.flutter-plus) by PlugFox
([notice](assets/snippets/LICENSE-flutter-plus.txt)).

## Features

### Chat with your agent

- **Claude Code, Codex, Gemini CLI** built in, plus any other ACP agent as a custom command. Pick the
  default in Settings or per chat.
- The agent's text, thinking, **tool calls**, **plan** and the files it changed arrive live. The
  **Changes** pane shows each change as a diff.
- **Comments on the lines of a change.** Point at a line in Changes, click the button beside it and write
  what should be different. "To the message" puts all comments with their files and code into the message
  field; you read them once more and send.
- **A review at the lines.** "Review" in Changes writes the request into the message field. The agent leaves
  each finding at the line it is about; you edit or delete them and hand over the ones you want fixed.
- **Take a message back.** "Restore files to before this message" undoes what the agent did to the files
  since then, whatever tool or command it used, and the restore itself has an Undo. Files that you or
  another chat changed too are marked and stay unless you pick them. Needs a git repository; its index,
  branches and stash are left alone, the snapshots lie in flarness's own folder (30 days, 2 GB at most).
  Files in `.gitignore`, databases and effects outside the project do not come back.
- **Commit, push and pull request** from the Changes pane. The files of the chat are selected, your other
  changes are listed below them, and files like `.env` or keys are never selected by themselves. "Ask the
  agent" puts a request to write the message and commit into the chat instead. A push shows the branch,
  the remote and the commits first; a pull request is created with `gh`, or on the page of GitHub, GitLab
  or Bitbucket when `gh` is not signed in, and work on the main branch gets a branch of its own. What git
  or a hook says is shown as it is. flarness never forces a push or amends.
- **The pull request of the branch** under it in Changes, with its checks (GitHub, with `gh` signed in).
  "Fix with the agent" beside a failed check puts its name and the end of its log into the message field.
  While checks run they are asked about every half minute, only with flarness in front. Nothing is merged,
  re-run or commented.
- **A chat in its own copy of the project.** A chip in a new chat gives it a branch in a folder of its own
  (`git worktree`, in `~/.flarness/copies`), so several agents work on one project at once, and none of them
  touches your files. Changes, Code and Run follow the open chat. "Merge into main" brings the commits back
  after a question; a conflict changes nothing, is named and can go to the agent. A copy goes with its last
  chat: uncommitted files are asked about, and commits that are nowhere else stay on their branch.
  It starts from the last commit, with the generated `.dart` files and what `.worktreeinclude` names
  (`.env`, `config/*.local.json`). The first run in a copy builds from nothing and takes the room of one more
  `build/`. Both apps have the same application ID: on a phone the app of the copy replaces the project's.
- **Permission requests** in a dialog: allow once, always (as a rule you can edit later) or reject.
- **Questions of the agent** in a card, with its options, their sketches and a field for your own
  answer: pick with ↑ ↓ or 1–9, answer with ↵, skip with Esc. Forms of MCP servers look the same.
- **Notifications** of macOS while flarness is in the background: an agent finished, waits for you or
  stopped. A click opens its chat.
- Mention files with `@`, drop files and images into the chat, queue the next message with ⌘↵ while
  the agent is still working, stop a turn. **Send now** on a queued message puts it into the running
  turn: the agent interrupts its answer for it (Claude Code and Codex). ↑ in the empty field brings back the
  messages sent before; ⇧⌘M and ⇧⌘I open the menus of the mode and the model, ⌘/ lists the keys.
- **Subagents** of Claude Code take one row each, with their state and number of steps; a click shows what
  they did.
- **The next message, suggested** by Claude Code after its answer: gray in the empty field, Tab takes it.
  A switch in Settings turns it off.
- **Fork a chat** from its menu: a new chat goes on from the end of this one with the same context, and
  this one stays as it is. The agent has to support it, as Claude Code and Codex do. Files changed in the
  copied part are restored from the first chat.
- **Continue a session of the terminal.** "Continue a session…" in the menu of a project lists what Claude
  Code and Codex keep for its folder and makes a chat of the one you pick, with its history. Close the
  session in the terminal first.
- Projects, chats and messages are kept locally (drift); a chat continues where it stopped with ACP
  `session/load` when the agent supports it. Search your chats (⌘K); ⌃Tab and ⇧⌃Tab go to the next and the
  previous one. A message you have not sent waits in its chat, also after a restart.
- **Find in the chat** (⌘F): messages, tool calls, the plan and questions; ↵ and ⇧↵ go to the older and the
  newer match.
- **As much of the work as you want to see** (⌃O, or Settings): the feed as usual; everything, with each
  output and thought open; or only the answers, with the steps between them in one row.
- **What is new.** A green dot marks a chat whose agent has finished, waits for you or stopped while you were
  in another one. "Mark as unread" puts the dot back. While another app is in front, the icon in the Dock
  shows how many chats have news.
- **Names by the agent.** A chat gets the short name Claude Code or Codex gives it; a name of your own stays.
- **What you sent before** (⌃R in the message field): finds a message by its words in all chats of the project and
  puts it into the field.
- **Put a message aside** (⌃S) to send another one first: it comes back into the field once that one has gone.
- **Pinned chats** stand above the others of their project.
- **A chat as Markdown**, copied or saved from its menu: the messages, one line for each tool call, the plan
  and the questions. Without thoughts, outputs and diffs; paths are relative to the project, and the home
  folder is `~`.
- **Copy buttons** on every answer and every block of code in it. Links open in the browser; the path of a
  project file opens that file in the editor, at the line it names.
- **Back to the terminal**: "Copy the command for the terminal" in the menu of a Claude Code or Codex chat
  gives `cd <folder> && claude --resume <id>` (or `codex resume <id>`).
- **A command of your own**: a message that starts with `!` (`!flutter test`) runs in the folder of the chat
  with your shell. The agent hears nothing; the end of the output comes back into the message field, for you
  to send or delete. You can look at another chat meanwhile. A command that takes more than ten minutes is ended.
- **The limit of your plan.** When Claude Code or Codex stops because of it, one click lets the chat go on by
  itself once it ends: the message waits in the queue, where you can change it, drop it or send it now. flarness
  has to stay open. The details of the usage show how much of the five hours and of the week is used (Claude Code).
- **A long chat**: what you read stays in place while an answer grows below; a button leads back to the end,
  ⌥↑ and ⌥↓ go from one message of yours to the next.
- **Open in…** VS Code, Cursor, Windsurf, Zed, Android Studio, IntelliJ IDEA or Xcode: in the menu of a
  project, and of a chat that works in a copy (macOS).
- **Side question** (⌘;) opens a copy of the chat over it: it knows the whole conversation, and the chat
  learns nothing of it. Closing it deletes the copy, "Keep as a chat" does not. For agents that can copy a
  chat (Claude Code, Codex).
- **The Mac stays awake** while an agent works (a switch in Settings), and **⌘+, ⌘−, ⌘0** draw the whole
  window larger, smaller, in the usual size.
- **Archive** takes a chat out of the sidebar and deletes nothing; "Show archived chats" in the menu of the
  project and search bring it back. Once the pull request of a copy is merged, its card offers to archive the
  chat.

![The Changes pane with comments on two lines of a diff](docs/images/review.png)

![A side question in a panel over its chat](docs/images/side-question.png)

![The search in a chat that shows only the answers; another chat has news](docs/images/find.png)

### Run the app, and point at a widget

![The Run tab: device, logs, hot reload and hot restart](docs/images/run.png)

- Devices, build mode and `launch.json` configurations; **hot reload** and **hot restart**; the logs
  of the run.
- **Send to agent**: a build error or a runtime error (`A RenderFlex overflowed…`) goes to the chat
  with its context.
- **Widget picker**: click a widget in the running app; the chat gets its name, the file and line
  where it is created, its ancestors and a screenshot of it.
- **Hands for the agent**: in a debug run it sees the elements on the screen, taps, types and
  scrolls, and gets the errors its action caused. Nothing is added to your app. The card says what
  is tapped or typed; "Always in this chat" allows the rest (Gemini shows its own words and
  options). Whether you are asked follows the agent's mode: in Codex's default mode its own reviewer
  decides, and a mode that skips permissions never asks.

### Read and edit the code

![The Code view: explorer, editor with Dart analysis](docs/images/code.png)

<table>
  <tr>
    <td align="center"><img width="380" alt="The completion list with the snippets for stf" src="docs/images/editor-snippets.png"><br>Snippets from the second letter</td>
    <td align="center"><img width="380" alt="The menu with Wrap with widget, Wrap with Center, Wrap with Padding and Extract Widget" src="docs/images/editor-actions.png"><br>⌘. wraps and extracts widgets</td>
  </tr>
  <tr>
    <td align="center"><img width="380" alt="The list of the files in which OrderTile becomes OrderCard" src="docs/images/editor-rename.png"><br>F2 renames in the whole project</td>
    <td align="center"><img width="380" alt="Package names from pub.dev for flutter_map in pubspec.yaml" src="docs/images/editor-pubspec.png"><br>Packages from pub.dev in <code>pubspec.yaml</code></td>
  </tr>
</table>

- **Chat | Both | Code** switch (⌘1, ⌘2, ⌘3): only the chat, only the code, or both side by side. The
  explorer, tabs and editor stay in sync with what the agent writes on disk.
- A right click on a file in Changes, the explorer or a tab shows it in Finder or copies its path.
- One `dart language-server` per project, running only while its code is in use: completion with
  auto-imports, errors and warnings in the editor, hover documentation, find references (⇧F12), back
  and forward, format on save (⇧⌥F).
- **⌘-click** a name (or F12) to open its declaration; with ⌘ held, the name under the pointer is
  underlined. On the declaration itself the same click opens its uses, for a class the places that
  create it first. ⇧⌘-click on a variable opens its class. **Open all** in the list of uses opens its
  files, 20 at most.
- **⌘.** opens a menu at the caret with the fixes and changes for the code there: missing imports,
  "Wrap with…", "Extract Widget" with a name of your choice, "Organize Imports". Type to filter, Enter
  applies, and one ⌘Z takes it back. It changes the open file only. A light bulb appears beside
  the caret's line: yellow when there is something to fix there, gray when the caret is on a widget
  you can wrap. A click on it opens the same menu.
- **F2** renames a name in the whole project. When more than the open file changes, a list shows the
  files and asks first; a file named after its class can get the new name too, and its imports are
  corrected. One ⌘Z takes it back everywhere.
- **Closing labels**: gray notes after the closing brackets say what they close (`// Column`). They are
  only drawn, not in the file; a switch in Settings turns them off.
- **Snippets**: 104 for Flutter (`stl`, `stf`, `initS`, `row`, …) besides the server's own (`stful`,
  `stless`), offered from the second letter. Tab goes from stop to stop, and a stop with a choice
  opens a list. They come from [Flutter Snippets](#thanks) and [Flutter Plus](#thanks), brought up to
  date; a switch in Settings turns them off.
- **Your own snippets** in the format of VS Code's `dart.json`: **Settings → General → My snippets**
  opens the file, and a saved change works at once. It is
  `~/Library/Application Support/com.bdaynabday.flutterCodeAgent/snippets/dart.json`.
- **Parameter hints**: after `(` or `,` in a call, or on ⇧⌘Space, a card shows the signature with the
  current parameter in bold.
- **`pubspec.yaml`**: package names from pub.dev, the latest version after `name: `, and the errors in
  the file.

### Flutter rules, built in

![Skills and rules: the built-in rules and their source](docs/images/rules.png)

The built-in rules are collected from the discussions in the
[Flutter 🎯 Dart](https://t.me/ru_dart) community chat and from the articles of
[Michael Lazebny](https://lazebny.io) and [PlugFox](https://plugfox.dev). Every claim is checked
against the Flutter SDK, the package sources or a program that was run, and every code example in
them compiles.

| Rule | What it covers |
| --- | --- |
| `architecture` | Project layout and layers; list, creation, deletion and by-id features with example files |
| `controllers` | `StateController` with one state recipe (idle, processing, successful, error), handlers, paginated lists, testing states |
| `bloc` | The same states with `package:bloc`: one event, one `on<>`, the global sequential queue (a project gets this or `controllers`) |
| `repositories` | Stateless repositories, streams that always close, UTF-8 bodies, safe drift schema changes |
| `dependencies` | Pure DI built by hand at startup; the HTTP client and its middlewares; startup retries |
| `widgets` | Widget conventions, performance (repaint boundaries, opacity, image sizes), keys, focus, popups |
| `navigation` | Declarative navigation: typed pages, push, pop and guards, no routing package |
| `dart` | Errors and exceptions, waiting for several futures, class modifiers, patterns, records |
| `localization` | gen-l10n, one function for every error message, styled parts of a sentence |
| `analytics` | `packages/analytics`: one class per event, `IAnalyticsReporter` behind Firebase Analytics or the log, limits, consent, tests |
| `security` | What an app cannot keep secret, the check before a release (keys, `.env`, git history, obfuscation), tokens, refresh and sign-out, OAuth with PKCE, biometrics |
| `testing` | mocktail, fakes, data providers, widget tests, sharding, `fakeAsync` |
| `testing-tools` | Which tool checks what: Patrol, Maestro, Playwright, `integration_test`, emulators by hand |
| `isolates` | `Isolate.run`, typed workers, what can be sent, plugins and Android background work |
| `tooling` | Dart scripts in `tool/`, CLIs, pub workspaces and Melos, CI with sharded tests and coverage |
| `configuration` | `--dart-define`, flavors, versioning, the changelog, assets, fonts and icons |
| `web` | Renderers, semantics, SEO, driving the app from Playwright |
| `documentation` | What goes into docs, agent instructions, tasks with checkable acceptance criteria |
| `generated-files` | `build_runner`, `build.yaml` |
| `package-freshness` | Check pub.dev for the latest version and status before adding a package |

The **Skills and rules** screen lists them next to your own rules and skills and the project's
`.claude/skills`. Turn any of them off, edit your own, or try a skill in the chat.

### Start a new project

![The new project wizard](docs/images/new-project.png)

`flutter create`, then the app lays out a project that follows the rules — no agent, no tokens,
the same every time:

- `lib/_core/`: the HTTP client with middlewares (logging, authentication), error reporting,
  config, a drift database, a controller observer, localization in English and Russian, utils and
  common widgets; every feature in its own folder in `lib/`;
- `packages/ui` as a pub workspace member with the theme and shared components, and
  `packages/analytics` with the analytics events and their reporter: Firebase Analytics or the log,
  chosen in the wizard next to the crash reporter;
- a strict `analysis_options.yaml`, `build.yaml`, a `Makefile`, a `README.md` with its commands,
  `CHANGELOG.md`, `scripts/` and `tool/dart/rename_project.dart`;
- CI for GitHub: `.github/workflows/ci.yaml` runs `make ci` on every pull request;
- `make check-release`, which looks for keys and `.env` files in the project, its git history and
  the finished builds, and for builds without obfuscation or signed with the debug key;
- `make release`, which builds the App Bundle and the IPA from `config/production.json`, runs that
  check on them and collects them with their symbols in `build/release/<version>/`,
  and keeps a copy of the symbols in `~/symbols/`, where `make clean` does not reach it;
- `docs/rules/`, `AGENTS.md` and `CLAUDE.md`, so any agent reads the rules;
- the newest version of every dependency at the moment of creation, `git init` and a first commit.

Two switches add a team to an app:

- **Team of agents**: a developer, a code reviewer and a tester for Claude Code in `.claude/agents/`,
  each of them optional, and `docs/team.md` with the path of a task from the request to `main`.
- **Board in Notion**: a product owner and a designer join, and the agents work with cards: they read
  the task there, write into its discussion and move its status. `docs/notion.md` describes the
  board. The wizard shows how to connect Claude Code to Notion, and the request to build the board
  waits in the new chat until you send it. The names on the board are Russian. The steps have not
  been run as a whole yet, so expect the agent to correct some of them.

### Settings

![Settings: the agents](docs/images/settings.png)

Agents with their sign-in status and the default one, MCP servers (passed to every session, turned
on per project), permission rules, the Flutter SDK, snippets, notifications, appearance (theme, density), the
language (English, Russian), keyboard shortcuts and the open-source licences.

**Usage** shows the tokens of the last 7, 30 or 90 days, by day and by project, as the agents reported them.

![Settings: the tokens of the last 30 days, a bar for each day, and the projects](docs/images/usage.png)

Environment variables, HTTP headers and `--dart-define` values you type for custom agents, MCP
servers and runs can be hidden with a toggle, and are kept unencrypted in the app's database on this
Mac.

## How the agent gets Flutter knowledge

```mermaid
flowchart LR
  user([You]) --> flarness[flarness]
  flarness <-- ACP --> agent[Claude Code / Codex / Gemini CLI]
  agent -- MCP --> appmcp["flarness's MCP server<br/>app_status · app_logs · runtime_errors<br/>hot_reload · hot_restart · screenshot<br/>ui_elements · tap · enter_text · scroll · skills"]
  agent -- MCP --> dartmcp["Dart MCP server<br/>analyzer · pub.dev · widget inspector"]
  agent -- reads --> rules["docs/rules/*.md · AGENTS.md"]
  flarness -- "flutter run --machine" --> app[Your running app]
  appmcp --- app
```

flarness runs `flutter run --machine` itself, so the agent's hot reload, logs and inspector work on
the same run you see in the Run tab.

## Requirements

- macOS (Linux and Windows are planned; the code has no macOS-only parts)
- Flutter 3.47 or newer (Dart 3.13)
- Node.js for the agent adapters: 22+ for Claude Code and Gemini CLI, 20+ for Codex
- An account or API key of the agent you use. Keys are read from your environment; the app stores none.
- Optional: `gh`, signed in, to create pull requests on GitHub without leaving the app

## Build from source

```bash
git clone https://github.com/sb-dor/flarness.git
cd flarness
flutter pub get                                         # also generates the localization
dart run build_runner build --delete-conflicting-outputs
flutter run -d macos
```

The macOS App Sandbox is off on purpose: the app has to start agents and `flutter`.

## Your own rules and skills

- **Rules** are Markdown files the agent follows in every chat. Add one in **Skills and rules → ＋ Add**;
  it applies to new and reopened chats. A project's own rules are its `docs/rules/` and `AGENTS.md`.
- **Skills** are instructions for one kind of task, loaded on demand through the app's MCP server
  (`/name` in the chat). Yours, the built-in ones and the project's `.claude/skills` are listed together.

The built-in rules live in [`assets/knowledge/rules/`](assets/knowledge/rules). Suggestions and
corrections are welcome — see [Contributing](CONTRIBUTING.md).

## Roadmap

Done: chat with Claude Code, Codex and Gemini CLI; run and hot reload; the widget picker; the Code
view with Dart analysis; the built-in rules; the new project wizard.

Next (release):

- CI on GitHub Actions: analyze, tests, macOS, Linux and Windows builds
- a signed and notarized macOS build as a DMG in GitHub Releases

The detailed plan is in [docs/PLAN.md](docs/PLAN.md) (in Russian).

## Development

The app follows its own architecture rules: [CLAUDE.md](CLAUDE.md) and
[docs/AI_INSTRUCTIONS.md](docs/AI_INSTRUCTIONS.md).

```bash
flutter analyze
flutter test
FLUTTER_RUN_TEST=1 flutter test --tags flutter test/integration   # real flutter, network
FLUTTER_SCREENSHOTS=1 flutter test test/screenshots              # regenerates docs/images
```

## License

[MIT](LICENSE)
