#!/bin/bash
# Generate the localizations and the build_runner code (freezed, drift, ...) of the app and of every
# package in the workspace (packages/*), then format the result.
set -euo pipefail

flutter pub get
flutter gen-l10n
dart run build_runner build --workspace --delete-conflicting-outputs

bash scripts/format.bash
