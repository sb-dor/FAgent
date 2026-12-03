# api_client

The HTTP client of the apps of this repository, exported by `lib/api_client.dart`:

- `ApiClient`, the interface the apps depend on.
- `ApiClientBase`, the shared logic, and `ApiClientHttp`, the client built on `package:http`.
- Middlewares: `logger_mw` and `authentication_interceptor`.
- `APIClientException`, and the failures a feature expects: `ExpectedException` and
  `RejectedException`.

Code is in `lib/src/`, the tests in `test/`.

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
cd packages/api_client && flutter pub add <dependency>
```

This package has no generated code, so there is nothing to run `build_runner` for here. To
generate code for the other packages of the workspace, from the repository root:

```bash
dart run build_runner build --workspace -d
# or
make generate
```

Run this package's tests:

```bash
cd packages/api_client && flutter test
```
