#!/bin/bash
# Generate the localizations and the build_runner code (freezed, drift, ...) of the app and of every
# package in the workspace (packages/*), then format the result.
set -euo pipefail

flutter pub get
flutter gen-l10n
dart run build_runner build --workspace --delete-conflicting-outputs

for folder in lib test packages/*/lib packages/*/test; do
  [ -d "$folder" ] || continue
  find "$folder" -name '*.dart' ! -name '*.*.dart' -exec dart format {} +
done
