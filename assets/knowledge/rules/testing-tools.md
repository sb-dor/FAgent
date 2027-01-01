---
name: testing-tools
description: "Which tool checks what: flutter_test, integration_test, Patrol, Maestro, Playwright, and checks by hand with adb and simctl on an emulator or a simulator."
---

# Testing tools

Which technology checks what in a Flutter project, and how to start each one. How to write Dart
tests is in `docs/rules/testing.md`.

## Rules

- Take the cheapest tool that can see the fault: a unit test before a widget test, a widget test
  before a run on a device. A path through the whole app is for what only a device shows.
- Write a flow for the main paths of the user, the ones checked before every release. What is checked
  once is quicker by hand.
- Prefer Patrol for new flows on a device, once the project has it. Setting it up is a task of its
  own.
- The file that goes to the store is checked with Maestro or by hand: Patrol and `integration_test`
  build an app of their own together with the test.
- Find an element by its text, label or identifier, not by coordinates, and wait for something to be
  visible, not for a time.
- Look up the version of a package on pub.dev before adding it (`docs/rules/package-freshness.md`).
- Do not send screenshots or statistics to other companies' servers unless the user agreed. The
  switches are named below.

## Which tool for what

| To check | Tool | Runs on |
|---|---|---|
| Logic, a controller, a repository | `flutter_test`, `mocktail`, `fake_async` | The computer, seconds |
| A screen or a widget, its states, every language, large text | Widget test of `flutter_test`, optionally with `patrol_finders` | The computer, seconds |
| How a widget looks, against a stored image | `matchesGoldenFile`, `alchemist` | The computer |
| Plugins, native libraries, the real database | `integration_test` | A device, an emulator or a desktop |
| A whole path of the user, with windows of the system | Patrol | Android, iOS, web; macOS is in alpha |
| A whole path in an app that is already built | Maestro | Android, the iOS simulator, web |
| A web page, or the app on the web | Playwright | Chromium, Firefox, WebKit |
| Sound, background work, the log, the network, attempts to break the app | By hand, with `adb` and `xcrun simctl` | An emulator or a simulator |
| Speed, battery, headphones, calls | By hand | A real phone only |

No tool here hears sound. That something plays is seen in the state of the system
(`adb shell dumpsys media_session`, `dumpsys audio`) or heard by a person.

## Patrol and Maestro

| | Patrol | Maestro |
|---|---|---|
| A flow is written in | Dart, in the project | YAML, beside the project |
| Finds an element by | Widget type, key, icon, text | What a screen reader sees: text, label, `Semantics(identifier: ...)`. Flutter keys are not visible to it |
| Windows of the system | Has commands for permission dialogs, notifications, Wi-Fi, dark mode | Taps them by their text, like any other screen |
| Checks | The app it builds together with the test | Any installed APK or simulator build, the signed APK too |
| Real phones | Android and iOS | Android only |
| The project needs | `patrol`, `patrol_cli`, a `patrol:` section in `pubspec.yaml`, changes in `android/` and `ios/` | Nothing |
| Flutter knowledge | Needed | Not needed |

## Patrol

Three packages of LeanCode:

- `patrol_finders`: only the short way to write widget tests. No native setup, runs with
  `flutter test`.
- `patrol`: tests on a device that also drive the system. Works on top of `flutter_test` and
  `integration_test`, needs `patrol_cli` and the native setup.
- `patrol_cli`: the command `patrol`. `flutter test` does not run Patrol's device tests.

```dart
patrolWidgetTest('signs up', ($) async {
  await $.pumpWidgetAndSettle(const MyApp());
  await $(#email).enterText('a@b.c'); // by Key('email')
  await $(SignUpButton).tap(); // by type, and it settles by itself
  await $('Welcome').waitUntilVisible(); // by text
});
```

```bash
export PATROL_ANALYTICS_ENABLED=false
patrol doctor
patrol test --target patrol_test/<name>_test.dart
```

- The tests on a device are in `patrol_test/`, unless `test_directory` in the `patrol:` section names
  another folder.
- On the web: `patrol test --device chrome`, with `--web-headless` in CI. It drives the browser with
  Playwright and needs Node.js 18 or newer.
- `patrol_cli` sends usage statistics unless `PATROL_ANALYTICS_ENABLED=false` is set.
- The documentation does not say whether a test goes on after the app itself is closed. Try that
  before moving a flow that closes the app and opens it again.

## Maestro

One program for all projects, in `~/.maestro`. The flows of a project are YAML files in its
`.maestro/`, one per path of the user, named after it (`delete-book.yaml`); shared steps are in
`.maestro/parts/`.

```bash
export PATH="$PATH:$HOME/.maestro/bin" MAESTRO_CLI_NO_ANALYTICS=1
maestro --device <id> test --test-output-dir <folder> .maestro/<flow>.yaml
```

- `takeScreenshot` puts its pictures into that folder; in the flow they have a name only, not a path.
- Never use `--analyze` or `maestro cloud` unless the user agreed: they send screenshots to a server.
- An element that Maestro cannot find by name may have no name for a screen reader either. Check that
  before working around it.
- In windows of the system, such as the file picker of iOS, a point inside the found element is
  allowed.
- Android joins the value and the name of a button ("Not saved, Save place"), iOS gives the value
  alone: a flow for both allows both.
- In its JavaScript `\W` takes every letter outside of `a-z`, Cyrillic too. Name the ones to keep:
  `/[^\wА-Яа-яЁё]/g`.
- Run one Maestro at a time: two at once disturb each other.
- It does not drive macOS, Windows or Linux apps.

## integration_test

Comes with Flutter, no native setup. It cannot tap windows of the system. Commands, screenshots and
performance numbers: "Integration tests" in `docs/rules/testing.md`.

## Playwright

For web pages. A Flutter app on the web is drawn on a canvas, so its semantics must be switched on
first: see "Browser automation" in `docs/rules/web.md`. Check the three browsers, a narrow and a wide
window.

## By hand: emulator and simulator

The Android SDK is in `~/Library/Android/sdk` on macOS, `~/Android/Sdk` on Linux and
`%LOCALAPPDATA%\Android\Sdk` on Windows, unless it was installed elsewhere (`flutter doctor -v` names
the folder). From there:

```bash
emulator/emulator -list-avds
emulator/emulator -avd <name>
platform-tools/adb -s <id> logcat
platform-tools/adb -s <id> emu kill
```

- `adb` gives the log, screenshots (`exec-out screencap -p`), the size of text and screen, the
  network and the state of services. `xcrun simctl` gives the log, screenshots, the theme, the size
  of text and the permissions of an iOS simulator.
- An emulator does not show the speed of a phone.
- `adb devices` lists the emulators and phones that run, `xcrun simctl list devices booted` the
  simulators.
- Put back the language, theme, size of text and size of screen, and shut down what you started.
