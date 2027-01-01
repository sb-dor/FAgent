#!/bin/bash
# Format tool/ and, in every member (apps/*, packages/*), lib/, test/, integration_test/ and tool/,
# skipping generated files (*.g.dart, *.freezed.dart, ...). The line length comes from
# formatter.page_width in analysis_options.yaml.
set -euo pipefail

for member in apps/*/ packages/*/; do
  [ -f "${member}pubspec.yaml" ] || continue
  for folder in lib test integration_test tool; do
    [ -d "${member}${folder}" ] || continue
    find "${member}${folder}" -name '*.dart' ! -name '*.*.dart' -exec dart format {} +
  done
done

if [ -d tool ]; then
  find tool -name '*.dart' ! -name '*.*.dart' -exec dart format {} +
fi
