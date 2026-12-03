# Core Packages Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every project made from "My architecture" keeps telemetry, the database and the HTTP
client in `packages/`, the HTTP client takes sizzle's interface / base / `http` shape, and each
package explains how to run commands for it.

**Architecture:** One-app projects reuse the monorepo's `_writeSharedPackages` and import rewrite.
The shared packages' template moves into `assets/project_template/architecture/packages/`, where
`ui` and `analytics` already live, so no file is renamed or rewritten on the way. `api_client`
is split into files without changing behaviour; the creation gate in
`test/integration/new_project_test.dart` proves the generated projects build, analyze and test.

**Tech Stack:** Flutter / Dart, pub workspaces, drift, `package:http`, build_runner.

**Spec:** `docs/superpowers/specs/2026-12-03-core-packages-design.md`

## Global Constraints

- Only projects created from now on change; nothing migrates existing projects, and "Add to
  project" keeps working on monorepos made before (they have no `README.md` in the packages, and
  their `api_client` keeps the old class layout).
- No automatic `{"data": …}` / `{"error": …}` unwrapping, no Cronet / Cupertino clients, no `core`
  package.
- The middleware chain is owned by `ApiClientBase`; status-code and socket-error mapping happens
  inside it, so middlewares still see `APIClientException$Authorization`, `$Network`, `$Client`.
- Response bodies over 1000 bytes are decoded in `compute`.
- In a one-app project the shared packages take the SDK constraint of the root `pubspec.yaml`;
  `packages/ui` and `packages/analytics` keep their template's.
- `packages/telemetry/crash_reporter.yaml` exists only in a monorepo.
- Repo text and commit messages in English; commits end with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Generated files are never edited; `flutter analyze` must stay clean, lints are not silenced.
- Do not restart or hot restart the user's running FAgent.

## Review Focus

- A one-app project with **log only** crash reports: `packages/telemetry` must not get
  `sentry_gateway.dart` nor `sentry` in its pubspec, and the app must not get `sentry` either.
  Pinned in Task 1.
- A one-app project with **Crashlytics**: its glue (`crashlytics_gateway.dart`, the reporter test)
  stays in the app and imports the module through `package:telemetry/telemetry.dart`. Pinned in
  Task 1 and by the Crashlytics case of the gate (Task 7).
- An app file that reaches only the web-safe part of the module must import
  `package:telemetry/portable.dart`, or `flutter build web` of a one-app project breaks. Pinned by
  the web build of the gate (Task 7).
- `make generate` in a one-app project must generate drift in `packages/database` and
  `packages/telemetry` (without `--workspace` it silently does not). Pinned in Task 5 and Task 7.
- A 401 must still reach an authentication middleware as `APIClientException$Authorization`
  (refresh and retry). Pinned in Task 3.

---

### Task 1: One-app projects write the shared packages

**Files:**
- Modify: `lib/project_creation/data/project_template.dart` (`monorepoSharedPackages`,
  `projectTemplateFiles`, `projectTemplateAppFiles` doc, `monorepoAppFile`,
  `skeletonPubAddArgumentsFor`, `skeletonPubAddArguments`)
- Modify: `lib/project_creation/data/project_creation_repository_impl.dart` (`_runStep` skeleton
  case, `_installSkeleton`, `_writeSharedPackages`, `_writeAppSkeleton`)
- Test: `test/project_creation/project_creation_repository_impl_test.dart`,
  `test/project_creation/project_template_test.dart`

**Interfaces:**
- Produces: `const List<String> sharedPackages = <String>['telemetry', 'database', 'api_client'];`
  (renamed from `monorepoSharedPackages`; every use renamed).
- Produces: `String appPackageFile(String text, {required String package})` (renamed from
  `monorepoAppFile`, same behaviour), applied to the app files of both layouts.
- Produces: `projectTemplateFiles` no longer lists `lib/_core/api_client/**` nor
  `lib/_core/database/database.dart` (they stay assets, read through `sharedPackageSources`).
- Produces: `_writeSharedPackages(_Run run, int index, String root, CrashReporter crashReporter,
  {required String sdkConstraint, required bool monorepo})`; writes `crashReporterConfigPath` only
  when `monorepo`.
- Produces: `skeletonPubAddArguments` = `skeletonPubAddArgumentsFor(uiPath: 'packages/ui',
  sharedPackagesPath: 'packages')`.

- [ ] **Step 1: Write the failing tests**

In `project_creation_repository_impl_test.dart`:

- Update `oneApp()` (the command list of a one-app project) to, in order: `flutter create`; app
  `pub add ...skeletonPubAddArguments`; `pub add material_ui` in `packages/ui`; analytics `pub add`
  in `packages/analytics`; then for each of `sharedPackages` `pub add
  ...sharedPackagePubAddArguments(name)` in `packages/<name>`; `pub get` at the root;
  `dart run build_runner build --workspace --delete-conflicting-outputs` at the root;
  `dart fix --apply --code=directives_ordering` at the root; `flutter analyze`.
- New test `'a one-app project gets telemetry, database and api_client as workspace members'`:

```dart
final runs = await build().create(request(gitInit: false)).toList();
expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
String read(String relative) => File(p.join(path(), relative)).readAsStringSync();
bool exists(String relative) =>
    FileSystemEntity.typeSync(p.join(path(), relative)) != FileSystemEntityType.notFound;
expect(
  read('pubspec.yaml'),
  contains(
    'workspace:\n  - packages/ui\n  - packages/analytics\n  - packages/telemetry\n'
    '  - packages/database\n  - packages/api_client\n',
  ),
);
for (final name in sharedPackages) {
  // The root's constraint (the fake `flutter create` writes ^3.10.4), once each.
  final pubspec = read('packages/$name/pubspec.yaml');
  expect(pubspec, contains('environment:\n  sdk: ^3.10.4\n'), reason: name);
  expect('resolution: workspace'.allMatches(pubspec), hasLength(1), reason: name);
}
expect(exists('lib/_core/api_client'), isFalse);
expect(exists('lib/_core/database'), isFalse);
expect(exists('lib/_core/telemetry/error_hub.dart'), isFalse);
expect(exists('lib/_core/telemetry/app_zone.dart'), isTrue);
expect(exists('test/_core/telemetry/error_hub_test.dart'), isFalse);
expect(exists('packages/telemetry/lib/src/error_hub.dart'), isTrue);
expect(exists('packages/telemetry/test/error_hub_test.dart'), isTrue);
expect(exists(crashReporterConfigPath), isFalse);
expect(read('lib/main.dart'), isNot(contains('package:avera_booking/_core/database')));
expect(read('lib/initialization/data/initialize_dependencies.dart'),
    isNot(contains('package:avera_booking/_core/telemetry/error_hub.dart')));
```

- New test `'a log-only one app gets no Sentry in the app or in packages/telemetry'`: with
  `crashReporter: CrashReporter.logOnly`, the app `pub add` and the `packages/telemetry` `pub add`
  contain no `'sentry'`, and `packages/telemetry/lib/src/sentry_gateway.dart` does not exist.
- New test `'a Crashlytics one app keeps its gateway and imports the module by package'`: with
  `crashReporter: CrashReporter.crashlytics`, `lib/_core/telemetry/crashlytics_gateway.dart`
  exists and `lib/_core/telemetry/crash_reporter.dart` contains
  `"import 'package:telemetry/telemetry.dart';"` and no `package:avera_booking/_core/telemetry/`
  import of a `telemetryModuleFiles` file.
- Fix the existing one-app tests that count written files or expect `lib/_core/telemetry/<module
  file>` (e.g. the count near line 470 and `'one app installs material_ui ...'`) to the new layout.

In `project_template_test.dart`, change `'repo, app, ui and shared files make up the one-app
list'` to `'repo, app and ui files make up the one-app list'` (`projectTemplateFiles` ==
repo ∪ app ∪ ui, no overlaps), and add to the existing pub-add test:

```dart
expect(skeletonPubAddArguments, contains('telemetry@{path: packages/telemetry}'));
expect(skeletonPubAddArguments, isNot(contains('drift')));
expect(skeletonPubAddArguments, isNot(contains('http')));
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/project_creation/`
Expected: FAIL — the new tests, `oneApp()` command list and the one-app list test.

- [ ] **Step 3: Implement**

- `project_template.dart`: the renames above; `projectTemplateFiles` without the api_client and
  database files; `skeletonPubAddArguments` with `sharedPackagesPath: 'packages'`; docs that said
  "a one-app project keeps them in `lib/_core/`" now say both layouts share them.
- `_runStep` skeleton case (new project): call `_writeSharedPackages` for both layouts, with
  `sdkConstraint: monorepo ? _sdkConstraint(run) : _appSdkConstraint(root)` and `monorepo:`;
  `_writeUiPackage` stays monorepo-only (one app gets `ui` through `projectTemplateFiles`).
  `_installSkeleton` gets `workspace: true` and `buildIn: root` for both.
- `String _appSdkConstraint(String root)`: `environment: sdk:` of the root `pubspec.yaml`
  (`_rootPubspec`); throws `_StepFailure('The root pubspec.yaml has no environment: sdk:')`.
- `_installSkeleton`: `sharedPackagesPath` is `'packages'` in one app; the shared-package `pub add`
  loop runs whenever `packagesWritten`, in both layouts.
- `_writeAppSkeleton`: the `transform` is `appPackageFile` in both layouts; no `_copyModule` into
  the app; the one-app `workspace:` block lists `packages/ui`, `packages/analytics`, then
  `sharedPackages` in order.

- [ ] **Step 4: Run the tests**

Run: `flutter test test/project_creation/ && flutter analyze`
Expected: all pass, `No issues found!`

- [ ] **Step 5: Commit**

```bash
git add lib/project_creation test/project_creation
git commit -m "feat(project_creation): one-app projects get telemetry, database and api_client packages"
```

---

### Task 2: The shared packages' template lives in `architecture/packages/`

Pure move: generated projects stay byte-for-byte the same.

**Files:**
- Move: `assets/project_template/monorepo/packages/{telemetry,database,api_client}/**` →
  `assets/project_template/architecture/packages/<same>/**`
- Move: `assets/project_template/architecture/lib/_core/database/database.dart` →
  `architecture/packages/database/lib/src/database.dart`; `architecture/lib/_core/api_client/**` →
  `architecture/packages/api_client/lib/src/**`, with `package:{{package}}/_core/database/` →
  `package:database/src/` and `package:{{package}}/_core/api_client/` → `package:api_client/src/`
  in their imports (what `sharedPackageSource` did at creation).
- Modify: `pubspec.yaml` (asset folders), `lib/project_creation/data/project_template.dart`,
  `lib/project_creation/data/project_creation_repository_impl.dart`
- Test: `test/project_creation/project_template_test.dart`,
  `test/project_creation/project_creation_repository_impl_test.dart`

**Interfaces:**
- Consumes: Task 1's `sharedPackages`, `_writeSharedPackages`.
- Produces: `sharedPackageTemplateFiles` — every file of the three packages, relative to
  `projectTemplateRoot` (`packages/<name>/...`), copied with `_copyTemplate(assetRoot:
  projectTemplateRoot, ...)`. `sharedPackageSources` and `sharedPackageSource` are deleted.

- [ ] **Step 1: Write the failing test**

In `project_template_test.dart`, group `'monorepo shared packages'` (rename the group to
`'shared packages'`): `'every file of the three packages is an asset'` checks
`File('$projectTemplateRoot$file').existsSync()` for every `sharedPackageTemplateFiles` entry,
and a new test:

```dart
test('the shared packages import themselves by package, never the app', () async {
  for (final file in sharedPackageTemplateFiles.where((f) => f.endsWith('.dart'))) {
    final text = await File('$projectTemplateRoot$file').readAsString();
    expect(text, isNot(contains('{{package}}')), reason: file);
    expect(text, isNot(contains('/_core/')), reason: file);
  }
});
```

- [ ] **Step 2: Run it to see it fail**

Run: `flutter test test/project_creation/project_template_test.dart`
Expected: FAIL — files not found under `architecture/packages/`.

- [ ] **Step 3: Move the files (`git mv`), update the asset folders in `pubspec.yaml`, the
  constants and `_writeSharedPackages`**

Drop `assets/project_template/monorepo/packages/` from `pubspec.yaml`; add
`architecture/packages/{telemetry,telemetry/lib,database,database/lib,database/lib/src,api_client,
api_client/lib,api_client/lib/src,api_client/lib/src/middleware}/`. Tests that read from the old
paths read from the new ones.

- [ ] **Step 4: Run the tests**

Run: `flutter test test/project_creation/ && flutter analyze`
Expected: all pass, `No issues found!`

- [ ] **Step 5: Commit**

```bash
git add -A assets/project_template pubspec.yaml lib/project_creation test/project_creation
git commit -m "refactor(project_creation): keep the shared packages' template next to ui and analytics"
```

---

### Task 3: `api_client` as interface, base and `http` implementation

**Files:** (all under `assets/project_template/architecture/packages/api_client/`)
- Create: `lib/src/api_client_base.dart`, `lib/src/api_client_http.dart`,
  `lib/src/middleware.dart`, `lib/src/api_client_exception.dart`,
  `test/api_client_http_test.dart`
- Modify: `lib/src/api_client.dart` (only the interface stays), `lib/api_client.dart` (exports),
  `lib/src/middleware/logger_mw.dart`, `lib/src/middleware/authentication_interceptor.dart`
  (imports), `pubspec.yaml` (`dev_dependencies: flutter_test: sdk: flutter`)
- Modify: `lib/project_creation/data/project_template.dart` (`sharedPackageTemplateFiles`),
  `pubspec.yaml` (asset folder `.../api_client/test/`)
- Test: `test/project_creation/project_template_test.dart`

**Interfaces:**
- Produces (in the template package):
  - `abstract interface class ApiClient` — `get(String path, {Map<String,String>? query,
    Map<String,String>? headers})`, `post/put/patch(String path, {Map<String,String>? headers,
    Map<String,Object?>? body})`, `delete(String path, {query, headers, body})`, all
    `Future<APIClientResponse>`; `void close()`.
  - `abstract base class ApiClientBase implements ApiClient` — constructor
    `ApiClientBase({required String baseUrl, Iterable<ApiClientMiddleware>? middlewares})`;
    `@protected Future<http.StreamedResponse> send(http.BaseRequest request)`.
  - `final class ApiClientHttp extends ApiClientBase` — `ApiClientHttp({required String baseUrl,
    http.Client? client, Iterable<ApiClientMiddleware>? middlewares})`.
  - Unchanged names: `ApiClientHandler`, `ApiClientMiddleware`, `ApiClientMiddlewareWrapper`,
    `APIClientRequest`, `APIClientResponse`, `APIClientException` and its three subclasses,
    `ExpectedException`, `RejectedException`, `ApiClient$LoggerMiddleware`,
    `AuthenticationInterceptor`, `AuthenticationHeaders`.

- [ ] **Step 1: Write the package's failing tests** in `test/api_client_http_test.dart`, against
  `package:http/testing.dart`'s `MockClient`:

  - `'joins the base URL, the path and the query'`: base `https://api.test/v1/`, `get('/items',
    query: {'q': 'a b'})` → request URL `https://api.test/v1/items?q=a+b`.
  - `'sends a JSON body and decodes a JSON response'`: `post('/items', body: {'a': 1})` → request
    `Content-Type` `application/json; charset=UTF-8`, body `{"a":1}`; response
    `{"id": 7}` → `response.body == {'id': 7}`.
  - `'decodes a body over 1000 bytes'`: a 2000-byte JSON response decodes equal to its source.
  - `'401 and 403 are authorization failures'`, `'404 with a JSON body is a client failure that
    keeps the body'` (`$Client`, `statusCode == 404`, `data == {'code': 'not_found'}`),
    `'500 is a network failure'`, `'a socket error is a network failure'`
    (`MockClient` throwing `http.ClientException`).
  - `'middlewares run in order and see the mapped exception'`: two
    `ApiClientMiddlewareWrapper(onRequest:, onError:)` record `['a-request', 'b-request']`, and on a
    401 the outer one's `onError` receives an `APIClientException$Authorization`.
  - `'a middleware can retry after a 401'`: a middleware that catches
    `APIClientException$Authorization` once and calls the inner handler again gets the second
    response (`MockClient` answering 401 then 200).

- [ ] **Step 2: Run them in a scratch copy and see them fail**

The package's tests run in a generated project; for this task run them in a copy:

```bash
S=/private/tmp/claude-501/-Users-avaz-StudioProjects-flutter-agent/b0174551-de3c-4dd1-a79a-1404c928c418/scratchpad/api_client_check
rm -rf "$S" && cp -R assets/project_template/architecture/packages/api_client "$S" && cd "$S" \
  && sed -i '' '/^resolution: workspace/d' pubspec.yaml \
  && flutter pub add http l meta shared_preferences && flutter test
```

Expected: FAIL — `ApiClientHttp` not defined.

- [ ] **Step 3: Split today's `api_client.dart` into the files above.** The body of today's
  `_createHandler` (send, status mapping, `_readErrorBody`, JSON decoding) becomes the innermost
  handler built by `ApiClientBase`, which calls `send` instead of `internalClient.send`; decoding
  over 1000 bytes goes through `compute`. Top comments of each file say what it holds.

- [ ] **Step 4: Run the scratch tests**

Run: the command of Step 2.
Expected: PASS, all tests.

- [ ] **Step 5: FAgent-side checks**

Add `test/api_client_http_test.dart` and the new `lib/src/` files to `sharedPackageTemplateFiles`
and the asset folder to `pubspec.yaml`. In `project_template_test.dart`, `'api_client.dart exports
ExpectedException and RejectedException'` also expects exports of `api_client_base.dart`, `api_client_http.dart`, `middleware.dart`,
`api_client_exception.dart`. The existing `'each package imports only what its pubspec and pub
add give it, and uses all'` covers `package:http/testing.dart` (part of `http`).

Run: `flutter test test/project_creation/ && flutter analyze`
Expected: all pass, `No issues found!`

- [ ] **Step 6: Commit**

```bash
git add -A assets/project_template/architecture/packages/api_client pubspec.yaml lib/project_creation test/project_creation
git commit -m "feat(project_template): api_client as an interface, a base class and an http client"
```

---

### Task 4: READMEs in the shared packages

**Files:**
- Create: `assets/project_template/architecture/packages/{telemetry,database,api_client}/README.md`
- Modify: `lib/project_creation/data/project_template.dart` (`sharedPackageTemplateFiles`)
- Test: `test/project_creation/project_template_test.dart`

**Interfaces:**
- Consumes: Task 2's `sharedPackageTemplateFiles`.

- [ ] **Step 1: Write the failing test**

```dart
test('each shared package explains its commands', () async {
  for (final name in sharedPackages) {
    final readme = 'packages/$name/README.md';
    expect(sharedPackageTemplateFiles, contains(readme));
    final text = await File('$projectTemplateRoot$readme').readAsString();
    for (final command in <String>[
      'flutter pub get',
      'cd packages/$name && flutter pub add',
      'cd packages/$name && dart run build_runner build -d',
      'dart run build_runner build --workspace -d',
      'make generate',
      'cd packages/$name && flutter test',
    ]) {
      expect(text, contains(command), reason: '$readme: $command');
    }
  }
  final database = await File('${projectTemplateRoot}packages/database/README.md').readAsString();
  expect(database, contains('schemaVersion'));
  expect(database, contains('migration'));
});
```

- [ ] **Step 2: Run it to see it fail**

Run: `flutter test test/project_creation/project_template_test.dart --plain-name "explains its commands"`
Expected: FAIL — README not listed.

- [ ] **Step 3: Write the three READMEs** (sections: what the package holds and who imports it
  through which library; "Commands" with the six commands above, each with one line saying where
  it runs and what it covers, and that one `pubspec.lock` at the root serves the workspace;
  database only: "Changing the schema" — tables and migrations live only here, raise
  `schemaVersion`, add the step to `migration`, run this package's generator). The same text
  serves one app and a monorepo (the commands run from the repository root).

- [ ] **Step 4: Run the tests**

Run: `flutter test test/project_creation/ && flutter analyze`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add assets/project_template/architecture/packages lib/project_creation test/project_creation
git commit -m "docs(project_template): how to run commands for each shared package"
```

---

### Task 5: One-app Makefile and scripts cover the packages

**Files:**
- Modify: `assets/project_template/architecture/Makefile`,
  `assets/project_template/architecture/scripts/{generate,format,test}.bash`
- Test: `test/project_creation/project_template_test.dart`

- [ ] **Step 1: Write the failing test**

```dart
test('one app generates, formats and tests every workspace member', () async {
  final makefile = await File('${projectTemplateRoot}Makefile').readAsString();
  final generate = await File('${projectTemplateRoot}scripts/generate.bash').readAsString();
  final format = await File('${projectTemplateRoot}scripts/format.bash').readAsString();
  final test = await File('${projectTemplateRoot}scripts/test.bash').readAsString();
  expect(generate, contains('dart run build_runner build --workspace --delete-conflicting-outputs'));
  expect(makefile, contains('dart run build_runner watch --workspace --delete-conflicting-outputs'));
  expect(makefile, isNot(contains(RegExp(r'build_runner (build|watch) --delete'))));
  expect(makefile, contains('bash scripts/generate.bash'));
  expect(makefile, contains('bash scripts/format.bash'));
  expect(makefile, contains('bash scripts/test.bash'));
  expect(format, contains('packages'));
  expect(test, contains('packages/*/'));
});
```

- [ ] **Step 2: Run it to see it fail**

Run: `flutter test test/project_creation/project_template_test.dart --plain-name "every workspace member"`
Expected: FAIL.

- [ ] **Step 3: Implement**

- `generate.bash`: `--workspace`; formats `lib test` and every `packages/*/lib`, `packages/*/test`
  (non-generated files, as `format.bash` does).
- `format.bash`: `find lib test packages -name '*.dart' ! -name '*.*.dart' -not -path '*/build/*'
  -exec dart format {} +`.
- `test.bash`: the root's `flutter test --no-pub --coverage --file-reporter json:reports/tests.json
  "$@"`, then for each `packages/*/` with a `test/` folder `(cd "$member" && flutter test --no-pub
  --coverage)`.
- `Makefile`: `generate` → `bash scripts/generate.bash`; `format`, `fix` → `bash
  scripts/format.bash`; `test` → `bash scripts/test.bash`; `analyze` keeps `flutter analyze
  --no-pub` and its format check over `lib test packages`; `ci` → generate / analyze / test via
  the scripts; `watch` with `--workspace`. Recipes stay tab-indented.

- [ ] **Step 4: Run the tests**

Run: `flutter test test/project_creation/ && flutter analyze`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add assets/project_template/architecture test/project_creation
git commit -m "feat(project_template): make generate, format and test cover the packages"
```

---

### Task 6: Rules describe one layout

**Files:**
- Modify: `assets/knowledge/rules/architecture.md` ("Where the pieces live" table and a short
  "Commands for one package" section), `generated-files.md`, `testing.md`, `dependencies.md`,
  `repositories.md`, `controllers.md`, `security.md`, `bloc.md`, `localization.md` — wherever they
  name `lib/_core/api_client/`, `lib/_core/database/` or the module in `lib/_core/telemetry/`.
- Test: `test/project_creation/project_template_test.dart` (or the rules' own test file if one
  checks rule text — `grep -rl "assets/knowledge/rules" test/`).

- [ ] **Step 1: Write the failing test**

```dart
test('the rules place the shared parts in packages only', () async {
  for (final file in Directory('assets/knowledge/rules').listSync().whereType<File>()) {
    final text = await file.readAsString();
    expect(text, isNot(contains('lib/_core/api_client')), reason: file.path);
    expect(text, isNot(contains('lib/_core/database')), reason: file.path);
  }
  final generated = await File('assets/knowledge/rules/generated-files.md').readAsString();
  expect(generated, contains('build_runner build --workspace'));
  final testing = await File('assets/knowledge/rules/testing.md').readAsString();
  expect(testing, contains('ApiClientHttp'));
  expect(testing, contains('MockClient'));
});
```

- [ ] **Step 2: Run it to see it fail**

Run: `flutter test test/project_creation/project_template_test.dart --plain-name "rules place"`
Expected: FAIL.

- [ ] **Step 3: Edit the rules**

- `architecture.md` table: rows for the module, the database and the HTTP client name only
  `packages/telemetry/`, `packages/database/`, `packages/api_client/`; the glue row keeps
  `lib/_core/telemetry/` (one app) and `apps/<app>/lib/_core/telemetry/` (monorepo). A section
  "Commands for one package" with the per-package `pub add`, `build_runner` and `flutter test`
  lines and a pointer to the packages' READMEs; the database line says schema changes stay in
  `packages/database`.
- Every `ApiClient(` construction in examples → `ApiClientHttp(`; `ApiClient` stays as the type of
  fields and parameters.
- `testing.md`: "No `IApiClient`" becomes: data providers are tested with a real `ApiClientHttp`
  over `MockClient`, not with a fake of the `ApiClient` interface, so the client's mapping runs.
- `generated-files.md`: `dart run build_runner build --workspace --delete-conflicting-outputs`
  from the root; inside one package without `--workspace`.

- [ ] **Step 4: Run the tests**

Run: `flutter test && flutter analyze`
Expected: all pass (the full suite: rule text is read by other tests too).

- [ ] **Step 5: Commit**

```bash
git add assets/knowledge/rules test
git commit -m "docs(rules): telemetry, database and api_client live in packages"
```

---

### Task 7: The creation gate checks the new layout

**Files:**
- Modify: `test/integration/new_project_test.dart`

- [ ] **Step 1: Extend the one-app test** `'the architecture template creates a project that
  passes analyze and test'`:
  - the module tests are in `packages/telemetry/test/` (not `test/_core/telemetry/`), with
    `telemetryModuleTestFiles.length` files;
  - after creation run, in the project, `bash scripts/test.bash` (exit 0; output mentions
    `packages/api_client` tests passing), then the README commands:
    `cd packages/database && dart run build_runner build -d` (exit 0) and
    `dart run build_runner build --workspace -d` at the root (exit 0);
  - keep `flutter build bundle` and `flutter build web`.
- [ ] **Step 2: Run the gate**

Run: `FLUTTER_RUN_TEST=1 flutter test --tags flutter test/integration/new_project_test.dart`
Expected: PASS — one app (Sentry), monorepo with every member kind, Crashlytics and log-only.

- [ ] **Step 3: Commit**

```bash
git add test/integration/new_project_test.dart
git commit -m "test(project_creation): the creation gate checks the shared packages of one app"
```
