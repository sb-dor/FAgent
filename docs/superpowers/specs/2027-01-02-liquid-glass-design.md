# Liquid Glass for a new project

## Why

The owner has a tested way to give a Flutter app the glass look of iOS 26, written down in one file. A new project
should be able to start with it: the wizard asks, and whoever does not want it gets nothing of it.

## What the user sees

In **New project**, for an app with the feature-first architecture, after the analytics: a switch **Liquid Glass**, off
by default. Without iOS among the platforms it is off and cannot be turned on, and the line below says why.

## What a project gets

| What | Where |
|---|---|
| The package `g1455`, the newest version at the moment of creation | `pubspec.yaml` of the app |
| The setting, the host, a piece of glass, the scrolling clear of it | `lib/_core/glass/` of the app |
| A test of when glass is drawn | `test/_core/glass/` of the app |
| What iOS tells: Reduce Transparency, a weak chip | `ios/Runner/AppDelegate.swift`, no file to add in Xcode |
| A startup step, the host above the navigator, the release at the end | `lib/initialization/` |
| The rule | `docs/rules/liquid-glass.md`, and a section of its own in `AGENTS.md` |

- The start screen stays as it is: glass needs something that scrolls under it, and an example would have to be deleted.
- Android, the Mac, Windows, Linux and the web look as they do without the switch.
- **Every** project with the skeleton now gives `MaterialApp` the light and the dark theme of `packages/ui`. They were
  written and connected to nothing. Without the dark one there is no glass at night.

## The rule

Made from the owner's file, with these changes:

- Nothing of the app it comes from: no "this app", no link to its documents, no sizes that were only drawn.
- The code that the project has is named and not repeated; the page under glass stays as an example.
- It leads to the skill that `g1455` ships inside the package, in the version the project has. Where the two differ,
  the rule wins.
- It names the version it was written with and no version to keep: the project takes the newest.

It is not one of the built-in rules: those go to every project and chat, and this one only makes sense with its code.

## Approaches

1. **The rule and the code** (chosen by the owner): an agent builds on widgets that are there and tested.
2. The rule alone: less in the project, but every agent copies the code out of the rule again.
3. Also a screen with glass tabs: nice at once, and then in the way.

## Left out

- "Add to project" of a monorepo does not ask for glass.
- The heat of the phone, Reduce Motion and bug 51 of the package: the owner did not take them.
