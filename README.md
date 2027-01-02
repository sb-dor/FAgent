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

You need macOS, Flutter 3.47+ and Node.js 22+ (20+ is enough for Codex alone).

```bash
git clone https://github.com/sb-dor/flarness.git && cd flarness
flutter pub get && dart run build_runner build --delete-conflicting-outputs
flutter run -d macos
```

1. **Settings → Agents**: sign in to Claude Code, Codex or Gemini CLI with your own subscription or API key.
2. **Open project**, or make one with **New project**.
3. Ask the agent in the chat. **Run** starts your app.

flarness has no AI of its own: it drives the agents you already use over the
[Agent Client Protocol](https://agentclientprotocol.com). It is in active development, and there are no
signed builds yet.

## Features

### Chat with your agent

- **Claude Code, Codex, Gemini CLI** or any other ACP agent, with tool calls, the plan and diffs live.
- **Review in place**: comment on the lines of a change, or let the agent leave its findings there.
- **Take a message back**: restore the files to what they were before it.
- **Commit, push and pull request** from the Changes pane, with the checks of the pull request.
- **Several agents at once**: a chat can work in its own copy of the project (`git worktree`).
- **Fork** a chat, ask a **side question**, or continue a session from the terminal.
- Search in all chats and in one, queued messages, notifications, token usage.

<table>
  <tr>
    <td align="center"><img width="400" alt="The Changes pane with comments on two lines of a diff" src="docs/images/review.png"><br>Comments on the lines of a change</td>
    <td align="center"><img width="400" alt="A side question in a panel over its chat" src="docs/images/side-question.png"><br>A side question over the chat</td>
  </tr>
  <tr>
    <td align="center"><img width="400" alt="The search in a chat that shows only the answers; another chat has news" src="docs/images/find.png"><br>Search in a chat</td>
    <td align="center"><img width="400" alt="Settings: the tokens of the last 30 days, a bar for each day, and the projects" src="docs/images/usage.png"><br>Tokens by day and by project</td>
  </tr>
</table>

### Run the app, and point at a widget

- Devices, build modes, `launch.json`, logs, **hot reload** and **hot restart**.
- **Widget picker**: click a widget in the running app, and the chat gets its code location and a screenshot.
- **Send to agent** hands over a build or runtime error with its context.
- **Hands for the agent**: in a debug run it can tap, type and scroll in your app.

![The Run tab: device, logs, hot reload and hot restart](docs/images/run.png)

### Read and edit the code

- Dart analysis, completion with auto-imports, go to declaration, find references, format on save.
- **⌘.** for quick fixes, "Wrap with…" and "Extract Widget"; **F2** renames in the whole project.
- 104 Flutter **snippets** and your own; package names and versions from pub.dev in `pubspec.yaml`.

![The Code view: explorer, editor with Dart analysis](docs/images/code.png)

<table>
  <tr>
    <td align="center"><img width="400" alt="The completion list with the snippets for stf" src="docs/images/editor-snippets.png"><br>Snippets from the second letter</td>
    <td align="center"><img width="400" alt="The menu with Wrap with widget, Wrap with Center, Wrap with Padding and Extract Widget" src="docs/images/editor-actions.png"><br>⌘. wraps and extracts widgets</td>
  </tr>
  <tr>
    <td align="center"><img width="400" alt="The list of the files in which OrderTile becomes OrderCard" src="docs/images/editor-rename.png"><br>F2 renames in the whole project</td>
    <td align="center"><img width="400" alt="Package names from pub.dev for flutter_map in pubspec.yaml" src="docs/images/editor-pubspec.png"><br>Packages from pub.dev in <code>pubspec.yaml</code></td>
  </tr>
</table>

### Flutter rules, built in

[Rule files](assets/knowledge/rules) on architecture, state, data, widgets, tests, security and tooling
go into each project's `docs/rules/`, so the agent builds features the same way every time. Turn any of
them off, or add your own rules and skills.

![Skills and rules: the built-in rules and their source](docs/images/rules.png)

### Start a new project

`flutter create`, then a ready architecture, without an agent or tokens: HTTP client, drift database,
localization, a UI package, analytics, CI, a `Makefile` with release checks, and the rules.

**Liquid Glass** is one switch for an app with iOS: panels like in iOS 26, drawn by
[g1455](https://pub.dev/packages/g1455), with a rule for the agents. Other platforms look the same.

Two options add a team: **agents** for Claude Code (developer, code reviewer, tester) and a **board in
Notion** with a product owner and a designer. The board is new: its steps have not been run as a whole yet.

![The new project wizard](docs/images/new-project.png)

### Settings

Agents, MCP servers, permission rules, the Flutter SDK, appearance, language (English, Russian) and
shortcuts. Environment variables, headers and `--dart-define` values you enter are kept unencrypted in the
app's database on this Mac.

![Settings: the agents](docs/images/settings.png)

## How it works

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

The agent works on the same run you see in the Run tab. The macOS App Sandbox is off on purpose: the app
has to start agents and `flutter`.

## Roadmap

Next: CI on GitHub Actions, then a signed macOS build in GitHub Releases. Linux and Windows are planned.
The detailed plan is in [docs/PLAN.md](docs/PLAN.md) (in Russian).

## Contributing

Issues and pull requests are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) has the setup, the checks and
the rules for the code.

## Thanks

To the [Flutter 🎯 Dart](https://t.me/ru_dart) community, whose discussions became the rules, and
to [Michael Lazebny](https://lazebny.io) and [PlugFox](https://plugfox.dev) for their articles and
templates.

The built-in snippets are based on two extensions for Visual Studio Code, both under the MIT licence:
[Flutter Snippets](https://marketplace.visualstudio.com/items?itemName=alexisvt.flutter-snippets) by
alexisvt ([notice](assets/snippets/LICENSE-flutter-snippets.txt)) and
[Flutter Plus](https://marketplace.visualstudio.com/items?itemName=plugfox.flutter-plus) by PlugFox
([notice](assets/snippets/LICENSE-flutter-plus.txt)).

## License

[MIT](LICENSE)
