# Analytics in the project template and the rules

## Intent

A new project made from "My architecture" gets analytics the way the user's own starters and
Michael Lazebny's sizzle_starter build it, and the agent follows the same design in any project
through a rule. The user's references, in order of weight:

1. `sb-dor/ML-s_sizzle_starter/common/analytics` and `sb-dor/sizzle_starter/core/analytics`: a
   workspace package `analytics` with `AnalyticsReporter`, `AnalyticsEvent` (name and a set of typed
   parameters), the sealed `AnalyticsParameter` (`StringAnalyticsParameter`,
   `NumberAnalyticsParameter`) and `FirebaseAnalyticsReporter` that logs and sends. Neither starter
   wires the package into its app; the wiring here is ours.
2. `sb-dor/flutter_animations_and_other_stuffs/lib/michael_lazebny_articles/analytics_reporter`:
   one class per event, a flag parameter sent as `'true'` / `'false'`, a logging interceptor.

## Goals

- `packages/analytics`, a pub workspace member, in every app made from the skeleton: one-app
  projects next to `packages/ui`, monorepos next to the shared packages (all apps use it).
- A choice in the New project wizard: **Firebase Analytics** or **Log only**, shown where the crash
  reporter choice is (only for the architecture skeleton). Default: Log only.
- The app starts the reporter in a startup step `'Analytics'` right after `'Error log'` and keeps it
  in `Dependencies.analytics`.
- A built-in rule `analytics.md`; the analytics part of `architecture.md` moves there.
- "Add to project" gives a new app in a monorepo the analytics the monorepo was made with.

## Non-goals

- Other services (PostHog, Amplitude): a second implementation behind the same interface later.
- A consent switch in the template: the template has none for crash reports either (sending is on
  when the service is configured). The rule says how an app with a switch does it.
- Analytics for packages and plugins (no skeleton).

## Anti-goals

- Analytics that can break what the user is doing: a failed send is logged, never thrown to the
  caller.
- Personal data in events or in the user id.

## Design (decided)

- Package files (`packages/analytics/`): `pubspec.yaml` (`resolution: workspace`), `.gitignore`,
  `lib/analytics.dart` exporting `src/`:
  - `analytics_event.dart`: `AnalyticsEvent` (`name`, `Set<AnalyticsParameter<Object>> parameters`,
    `toParameters()` that checks the Firebase limits in debug builds) and the sealed
    `AnalyticsParameter<T>` with `StringAnalyticsParameter`, `NumberAnalyticsParameter`,
    `FlagAnalyticsParameter` (`'true'` / `'false'`).
  - `analytics_reporter.dart`: `IAnalyticsReporter` with `logEvent`, `setUserId`, `setEnabled`.
  - `log_analytics_reporter.dart`: writes each call to `l` (`package:l`), sends nothing.
  - `firebase_analytics_reporter.dart` (Firebase only): writes to `l`, then calls
    `FirebaseAnalytics`; errors go to `l.w`, never to the caller.
  - `create_analytics_reporter.dart`: `createAnalyticsReporter()` returns the Firebase reporter on
    Android, iOS, macOS and the web when `Firebase.initializeApp()` succeeds, else the log reporter
    (log-only projects: always the log reporter). A repeated `Firebase.initializeApp()` without
    options returns the running default app (firebase_core_platform_interface 8.2.0), so the
    crash reporter and analytics each call it.
  - Tests: `test/analytics_event_test.dart`, and with Firebase `test/firebase_analytics_reporter_test.dart`
    and `test/create_analytics_reporter_test.dart`, with a `Fake` of `FirebaseAnalytics` as the
    template's Crashlytics test does (no mocktail dependency).
- App side: `Dependencies.analytics` (`late final IAnalyticsReporter`), the `'Analytics'` step, the
  app depends on `analytics` by path; `projectPackages` lists `analytics`.
- One app: the root `pubspec.yaml` lists `packages/analytics` under `workspace:`. Monorepo: the
  `packages/*` glob already covers it; the choice is kept in `packages/analytics/analytics.yaml`
  for "Add to project", like `packages/telemetry/crash_reporter.yaml`.
- `pub add` in the package: `l`, and with Firebase `firebase_core`, `firebase_analytics`
  (`visibleForTesting` and `setEquals` come from `flutter/foundation.dart`).
- A monorepo made before this change has no `packages/analytics`: "Add to project" writes it (log
  only) with `analytics.yaml`, commits it with the new app, and deletes it on a rollback.

## Left to the builder

- Wording of the wizard labels; the exact text of the rule; test names.
