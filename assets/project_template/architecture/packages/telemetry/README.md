# telemetry

The error log, the error queue, secret redaction and the crash reporter gateway of every app in
this repository.

- `lib/telemetry.dart` exports the whole module. It needs `dart:io`, drift and SQLite. An app's
  glue (`lib/_core/telemetry/`) imports it.
- `lib/portable.dart` exports only the part that also compiles for the web (`clip`, `log_zone`,
  `redact`). Code that the web build reaches imports this one.
- The module's code is in `lib/src/`, its tests in `test/`.

## Commands

All packages of this repository are members of one pub workspace (`resolution: workspace`), so
there is a single `pubspec.lock`, at the repository root. Run the commands below from the
repository root unless a line starts with `cd`.

Install dependencies. This resolves the whole workspace, whichever folder you run it in:

```bash
flutter pub get
```

Add a dependency to this package only (add `--dev` for a dev dependency):

```bash
cd packages/telemetry && flutter pub add <dependency>
```

Generate code for this package only:

```bash
cd packages/telemetry && dart run build_runner build -d
```

Generate code for every package of the workspace, from the repository root:

```bash
dart run build_runner build --workspace -d
# or
make generate
```

Run this package's tests:

```bash
cd packages/telemetry && flutter test
```
