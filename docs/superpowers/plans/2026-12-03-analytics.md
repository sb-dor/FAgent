# Analytics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** New projects from "My architecture" get a `packages/analytics` workspace package (Firebase
Analytics or log only, chosen in the wizard), started in the app's initialization, and a built-in
`analytics` rule describes the design.

**Architecture:** The package lives in the template assets like `packages/ui`; the choice decides
which of its files and packages the project gets, the same way `CrashReporter` does for the crash
reporter. The app depends on it by path and starts it in an `'Analytics'` step. A monorepo keeps
the choice in `packages/analytics/analytics.yaml` for "Add to project".

**Tech Stack:** Dart 3.14 / Flutter 3.50, `package:l`, `firebase_core`, `firebase_analytics`,
`mocktail`, freezed (the request model).

**Spec:** `docs/superpowers/specs/2026-12-03-analytics-design.md`

## Global Constraints

- Package name `analytics`, folder `packages/analytics`, `resolution: workspace`, imported as
  `package:analytics/analytics.dart`.
- Choice enum `AnalyticsService { firebase, logOnly }` on `NewProjectRequest.analytics`, default
  `AnalyticsService.logOnly`; the wizard shows it only with the skeleton (where the crash reporter
  choice shows).
- Logging through `l` from `package:l`, never a `Logger` field.
- A failed send is logged with `l.w` and never thrown to the caller.
- `pub add` takes no versions (newest at creation), as `skeletonPubAddArgumentsFor` does.
- Repository text, code and commits in English; UI strings in English and Russian.

## Review Focus

- A Firebase project before `flutterfire configure`: `Firebase.initializeApp()` throws; the app
  must start with the log reporter (Task 1 test `falls back to the log reporter when Firebase does
  not start`).
- Crashlytics and Firebase Analytics in one project: two `Firebase.initializeApp()` calls; the
  second returns the running app (firebase_core_platform_interface 8.2.0), no `duplicate-app`
  (Task 5 integration creates this pair).
- A log-only project must not import Firebase anywhere (Task 1 test `a log-only analytics package
  names no Firebase`).
- A `bool` or a long string in an event: debug assert, not a runtime failure of Firebase in release
  (Task 1 test on `toParameters`).
- "Add to project" in a monorepo made before this change has no `analytics.yaml`: the add must
  still work (Task 3 test `an add into a monorepo without packages/analytics gives the log
  reporter`).

---

### Task 1: The package in the template

**Files:**
- Create under `assets/project_template/architecture/packages/analytics/`: `pubspec.yaml`,
  `.gitignore`, `lib/analytics_firebase.dart`, `lib/analytics_log_only.dart` (each becomes
  `lib/analytics.dart`), `lib/src/analytics_event.dart`, `lib/src/analytics_reporter.dart`,
  `lib/src/log_analytics_reporter.dart`, `lib/src/firebase_analytics_reporter.dart`,
  `lib/src/create_analytics_reporter_firebase.dart`, `lib/src/create_analytics_reporter_log_only.dart`
  (each becomes `lib/src/create_analytics_reporter.dart`), `test/analytics_event_test.dart`,
  `test/firebase_analytics_reporter_test.dart`, `test/create_analytics_reporter_test.dart`
- Modify: `lib/project_creation/models/new_project_request.dart` (enum only),
  `lib/project_creation/data/project_template.dart`, `pubspec.yaml` (asset folders)
- Test: `test/project_creation/project_template_test.dart` (group `analytics`)

**Interfaces:**
- Produces (template Dart): `abstract interface class IAnalyticsReporter { Future<void>
  logEvent(AnalyticsEvent event); Future<void> setUserId(String? id); Future<void> setEnabled(bool
  enabled); }`; `base class AnalyticsEvent { const AnalyticsEvent(this.name, {this.parameters =
  const {}}); final String name; final Set<AnalyticsParameter<Object>> parameters; Map<String,
  Object> toParameters(); }`; `sealed class AnalyticsParameter<T extends Object>` with
  `StringAnalyticsParameter`, `NumberAnalyticsParameter`, `FlagAnalyticsParameter` (value sent as
  `'true'`/`'false'`); `final class LogAnalyticsReporter implements IAnalyticsReporter`;
  `final class FirebaseAnalyticsReporter implements IAnalyticsReporter` (`{FirebaseAnalytics?
  analytics}`); `Future<IAnalyticsReporter> createAnalyticsReporter({@visibleForTesting
  initializeFirebase, @visibleForTesting createFirebaseReporter})`.
- Produces (FAgent): `enum AnalyticsService { firebase, logOnly }`; `const String
  analyticsPackageRoot = 'packages/analytics/'`; `Map<String, String>
  analyticsPackageFiles(AnalyticsService service)` (template path → project path); `List<String>
  analyticsPubAddArguments(AnalyticsService service)`; `const String analyticsConfigPath =
  'packages/analytics/analytics.yaml'`; `String analyticsConfig(AnalyticsService)`;
  `AnalyticsService? readAnalyticsConfig(String text)`.

- [ ] **Step 1:** Tests in `project_template_test.dart`, group `analytics`: `every analytics file is
  an asset`; `firebase gets the Firebase reporter and its test, log only does not` (keys/values of
  `analyticsPackageFiles`); `a log-only analytics package names no Firebase` (no written file of
  `logOnly` contains `firebase`); `pub add of each service` (`logOnly` → `['l', 'meta',
  'dev:mocktail']`, `firebase` → adds `'firebase_core', 'firebase_analytics'`); `the analytics
  config round-trips` for both values and `readAnalyticsConfig('')` → `null`.
- [ ] **Step 2:** Run `flutter test test/project_creation/project_template_test.dart` — FAIL
  (undefined names).
- [ ] **Step 3:** Write the template files and the FAgent constants above; add the
  `packages/analytics/` folders to `pubspec.yaml` assets. `toParameters` checks in debug: event and
  parameter names `^[A-Za-z][A-Za-z0-9_]{0,39}$` without `firebase_`/`google_`/`ga_`, at most 25
  parameters, strings up to 100 characters (the limits now in `architecture.md`). The template
  tests: `toParameters` of a `FlagAnalyticsParameter` gives `'true'`; the Firebase reporter calls
  `logEvent(name:, parameters:)` (mocktail) and swallows a thrown error; `createAnalyticsReporter`
  `falls back to the log reporter when Firebase does not start`.
- [ ] **Step 4:** Run the test file — PASS.
- [ ] **Step 5:** Commit `feat(project_creation): the analytics package of the template`.

### Task 2: The choice in the wizard

**Files:**
- Modify: `lib/project_creation/models/new_project_request.dart` (field), regenerate freezed;
  `lib/project_creation/widgets/new_project_form.dart`; `lib/_core/localization/intl_en.arb`,
  `intl_ru.arb`
- Test: `test/project_creation/new_project_form_test.dart`

**Interfaces:**
- Consumes: `AnalyticsService` (Task 1).
- Produces: `NewProjectRequest.analytics` (`@Default(AnalyticsService.logOnly)`).

- [ ] **Step 1:** Tests: `the analytics choice shows with the skeleton and defaults to log only`;
  `choosing Firebase Analytics puts it in the request`; `no analytics choice without the skeleton`
  (same condition as the crash reporter field).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Field `_analytics`, `_analyticsField(context)` next to `_crashReporterField`, the
  same chip widget; strings `newProjectAnalytics` ("Analytics" / "Аналитика"),
  `newProjectAnalyticsFirebase` ("Firebase Analytics"), `newProjectAnalyticsLogOnly` ("Log only" /
  "Только лог").
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat(project_creation): choose analytics before creating a project`.

### Task 3: Creation writes and wires the package

**Files:**
- Modify: `lib/project_creation/data/project_creation_repository_impl.dart`,
  `lib/project_creation/data/project_template.dart` (`skeletonPubAddArgumentsFor` gains
  `analyticsPath`), template `lib/initialization/data/initialize_dependencies.dart`,
  `lib/initialization/models/dependencies.dart`, and the `projectPackages` set of the template
- Test: `test/project_creation/project_creation_repository_impl_test.dart`,
  `project_template_test.dart`

**Interfaces:**
- Consumes: Task 1 constants, `NewProjectRequest.analytics`.
- Produces: in a new project, `Dependencies.analytics` (`late final IAnalyticsReporter`) and the
  step `'Analytics'` right after `'Error log'`.

- [ ] **Step 1:** Tests: `a one-app project gets packages/analytics as a workspace member` (root
  `pubspec.yaml` lists `- packages/analytics`, the app's `pub add` has
  `analytics@{path: packages/analytics}`, the package's `pub add` ran in `packages/analytics`);
  `a monorepo writes packages/analytics and analytics.yaml`; `an add into a monorepo takes the
  analytics of analytics.yaml`; `an add into a monorepo without packages/analytics gives the log
  reporter` (writes the package with `logOnly`); template test `the second startup step is
  'Analytics' and the dependencies hold the reporter`.
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** `_writeAnalyticsPackage(run, index, root, service)` (copy with renames), called
  for one app and for a monorepo; `pub add` in `packages/analytics` with
  `analyticsPubAddArguments`; workspace line; `analytics.yaml` in a monorepo; for an add,
  `_sharedAnalytics(root)` reads it (missing package → write it with `logOnly`); `projectPackages`
  gets `'analytics'`.
- [ ] **Step 4:** Run both test files — PASS.
- [ ] **Step 5:** Commit `feat(project_creation): new projects start the analytics reporter`.

### Task 4: The rule

**Files:**
- Create: `assets/knowledge/rules/analytics.md`
- Modify: `assets/knowledge/rules/architecture.md` (the "Analytics events" section moves out; "Several
  services behind one interface" points to `analytics.md`), `test/fixtures/knowledge_templates/pubspec.yaml`
  (+ `l`, `firebase_core`, `firebase_analytics`), `test/skills/builtin_knowledge_content_test.dart`
  (the set gets `analytics`), `README.md` (18 rules, the table, the wizard)

- [ ] **Step 1:** Add `analytics` to the expected set — FAIL.
- [ ] **Step 2:** Write the rule: the package and its four files as `// file:` blocks, events as
  classes, where to send from (a controller or bloc gets `IAnalyticsReporter` in its constructor;
  widgets never call it), Firebase limits, no personal data, consent (Info.plist
  `FIREBASE_ANALYTICS_COLLECTION_ENABLED`, manifest `firebase_analytics_collection_enabled`, then
  `setEnabled(true)`), testing with a recording fake, several services through a merged reporter.
- [ ] **Step 3:** Run `flutter test test/skills/builtin_knowledge_content_test.dart` (compiles the
  examples) — PASS.
- [ ] **Step 4:** Commit `docs(rules): analytics`.

### Task 5: Real creation

- [ ] **Step 1:** Extend `test/integration/new_project_test.dart`: the Crashlytics app gets
  `AnalyticsService.firebase`; the monorepo keeps `logOnly`.
- [ ] **Step 2:** Run `FLUTTER_RUN_TEST=1 flutter test --tags flutter test/integration/new_project_test.dart`
  — PASS (creation runs `flutter analyze`; the test runs `flutter test` and builds).
- [ ] **Step 3:** `flutter analyze`, `flutter test` in FAgent — clean; commit if anything changed.
