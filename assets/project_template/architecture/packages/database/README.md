# database

The drift database of the apps of this repository: `AppDatabase`, exported by
`lib/database.dart`. Its tables are in `lib/src/`, next to `lib/src/database.dart`. Apps import
`package:database/database.dart`. The error log is not here: it has its own file, in `telemetry`.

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
cd packages/database && flutter pub add <dependency>
```

Generate code for this package only:

```bash
cd packages/database && dart run build_runner build -d
```

Generate code for every package of the workspace, from the repository root:

```bash
dart run build_runner build --workspace -d
# or
make generate
```

This package has no tests yet. To add them, create a `test/` folder and add `flutter_test` as a dev
dependency:

```bash
cd packages/database && flutter pub add 'dev:flutter_test@{sdk: flutter}'
```

Then run this package's tests:

```bash
cd packages/database && flutter test
```

## Changing the schema

Tables and migrations live only in this package. Change them if you know database design and
migrations; leave them to whoever does otherwise.

For every schema change:

1. Add or edit the table in `lib/src/` and list it in `tables:` of `@DriftDatabase` in
   `lib/src/database.dart`.
2. Raise `schemaVersion` in `AppDatabase`.
3. `AppDatabase` has no `migration` override yet: the first time the schema changes, override
   `migration` with a `MigrationStrategy(onUpgrade: …)`. After that, add one step per version.
4. Run this package's generator:

```bash
cd packages/database && dart run build_runner build -d
```
