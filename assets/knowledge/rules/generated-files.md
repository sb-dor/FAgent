---
name: generated-files
description: "Never edit generated files; run build_runner after touching annotations; build.yaml decides where each generator runs."
---

# Generated files

- Never edit `*.freezed.dart`, `*.g.dart`, `*.gen.dart`, `*.generated.dart` or localization output
  under `lib/_core/localization/generated/`. They are gitignored; regenerate them (`make generate`,
  also after a clone).
- A new project's `.gitignore` lists `*.freezed.dart`, `*.g.dart`, `*.gen.dart`, `*.gr.dart`,
  `*.config.dart`, `*.mocks.dart` and `lib/_core/localization/generated/`. A generator with another
  ending gets its own line there.
- What `drift_dev make-migrations` writes in `packages/database/` stays in git
  (`lib/src/database.steps.dart`, `drift_schemas/` and `test/drift/`):
  they are the history of the database, and build_runner does not write them.
- A file git already tracks stays in git after a line in `.gitignore`. Take it out once, keeping it on
  disk: `git rm --cached <file>`, then commit.
- Run build_runner after touching `@freezed`, a `part '*.freezed.dart'`/`'*.g.dart'`, Drift tables,
  JSON annotations or FlutterGen assets, from the root:
  `dart run build_runner build --workspace --delete-conflicting-outputs` (or `make generate`), then
  format what you changed. A project that is not a pub workspace drops `--workspace`.
- A generator runs only where `build.yaml` lets it. A file that uses it somewhere else gets no
  generated part, so its `part` directive fails to resolve: add the folder to `build.yaml`. See
  "build.yaml".
- In a pub workspace (a new project is one: the app and its `packages/`), run it once at the root
  for every member: `dart run build_runner build --workspace --delete-conflicting-outputs`, or
  `make generate` (`-d` is short for `--delete-conflicting-outputs`; build_runner 2.14 or later),
  not a loop that runs it in each package. For one package only, run it inside that package
  without `--workspace`: `cd packages/database && dart run build_runner build -d`. Each member's own
  `build.yaml` still decides where its generators run (checked: a member's `generate_for` left a
  `@freezed` file outside it without output). See "Commands at the root" in
  `docs/rules/tooling.md`.

## build.yaml

`build.yaml` at the project root tells build_runner which files to read and where each generator
runs. Limiting a generator to the files that use it keeps every build fast, since a builder
otherwise reads every file of `lib/` and `test/`. New projects start with:

```yaml
targets:
  $default:
    sources:
      - $package$
      - pubspec.yaml
      - lib/**
      - test/**
    builders:
      freezed:
        generate_for:
          - lib/**/controller/*.dart
```

- freezed is for the states of the controllers (see "One recipe for states" in
  `docs/rules/controllers.md`), so it runs only in `controller/` folders. Checked: with this file,
  a `@freezed` class in `lib/home/controller/` got its `.freezed.dart`, and one in
  `lib/home/models/` got none, with no warning from build_runner.
- Another generator gets its own entry when the project adds it, limited the same way, in the
  `build.yaml` of the member that uses it. drift runs in `packages/database/`, so its entry goes
  in `packages/database/build.yaml`, with paths inside that package:

```yaml
targets:
  $default:
    builders:
      drift_dev:
        generate_for:
          include:
            - lib/src/**
        options:
          databases:
            app_database: lib/src/database.dart
          data_class_to_companions: true
          mutable_classes: false
```

- Configure only builders the project depends on: an entry for a package that is not installed
  only adds a warning to every build.

## Repository statistics

Generated and vendored files that are committed (a compiled `web/drift_worker.js`, a bundled
JavaScript or WebAssembly library) count in GitHub's language bar and show up in pull request
diffs. Mark them in `.gitattributes`:

```
web/drift_worker.js linguist-generated
web/vendor/** linguist-vendored
```

`linguist-generated` leaves the file out of the language statistics and collapses its diff in
pull requests; `linguist-vendored` is for third-party code and leaves it out of the statistics.
Generated Dart files need no entry: they are gitignored.

