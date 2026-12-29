# {{package}}

A monorepo of Flutter apps and the packages they share. Replace this line with what they do and for
whom.

## Start

You need Flutter (the version CI runs with is in `.github/workflows/ci.yaml`) and `make`. Windows
has no `make`: install it, or run the commands of the `Makefile` by hand.

```bash
make generate   # get the packages, generate code and localizations
make run        # run the first app; APP=<folder> picks another, DEVICE=chrome the device
```

## Commands

`make help` lists every command. The ones used most:

| Command | What it does |
| --- | --- |
| `make` | generates code, formats, analyzes and tests: run it before a commit |
| `make test` | tests every member; `APP=<folder> TEST=test/home/` one file or folder of an app |
| `make ci` | what CI runs on every pull request |
| `make release APP=<folder>` | builds an app for Google Play and the App Store and checks the builds |

## Structure

- `apps/<folder>/`: one app each.
- `packages/<folder>/`: code the apps share.
- `docs/rules/`: how code is written here. `AGENTS.md` lists the rules for coding agents.

All of them are members of one pub workspace with one `pubspec.lock`, at the root.

## Configuration

`make run` reads `config/development.json` and the builds read `config/production.json`, both at the
root, when the file exists; `ENV=staging` picks `config/staging.json`:

```json
{"API_BASE_URL": "https://..."}
```

`config/sentry.local.json` holds the Sentry DSN and stays out of git. Values passed this way end up in
the apps: never put a secret there.
