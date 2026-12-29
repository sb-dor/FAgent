# {{package}}

A Flutter app. Replace this line with what it does and for whom.

## Start

You need Flutter (the version CI runs with is in `.github/workflows/ci.yaml`) and `make`. Windows
has no `make`: install it, or run the commands of the `Makefile` by hand.

```bash
make generate   # get the packages, generate code and localizations
make run        # run the app; DEVICE=chrome picks the device
```

## Commands

`make help` lists every command. The ones used most:

| Command | What it does |
| --- | --- |
| `make` | generates code, formats, analyzes and tests: run it before a commit |
| `make test` | tests the app and every package; `TEST=test/home/` only one file or folder |
| `make ci` | what CI runs on every pull request |
| `make release` | builds for Google Play and the App Store, checks the builds and collects them |

## Structure

- `lib/_core/`: shared code: configuration, localization, error log, utilities, widgets.
- `lib/initialization/`: the startup and the dependencies.
- `lib/<feature>/`: one folder per feature.
- `packages/`: `ui`, `analytics`, `telemetry`, `database` and `api_client`, one pub workspace with the
  app.
- `docs/rules/`: how code is written here. `AGENTS.md` lists the rules for coding agents.

## Configuration

`make run` reads `config/development.json` and the builds read `config/production.json`, when the file
exists; `ENV=staging` picks `config/staging.json`. The names of the values are in
`lib/_core/constant/config.dart`:

```json
{"API_BASE_URL": "https://..."}
```

`config/sentry.local.json` holds the Sentry DSN and stays out of git. Values passed this way end up in
the app: never put a secret there.
