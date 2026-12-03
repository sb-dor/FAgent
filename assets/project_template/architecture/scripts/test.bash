#!/bin/bash
# Run the tests of the app and of every package (packages/*) that has a test/ folder, with coverage
# (coverage/lcov.info). The app also writes a JSON report (reports/tests.json) for CI.
set -euo pipefail

flutter test --no-pub --coverage --file-reporter json:reports/tests.json "$@"

for member in packages/*/; do
  [ -f "${member}pubspec.yaml" ] || continue
  [ -d "${member}test" ] || continue
  echo "==> ${member}"
  (cd "$member" && flutter test --no-pub --coverage)
done
