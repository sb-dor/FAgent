#!/bin/bash
# Format the app (lib/, test/, integration_test/, tool/) and every package (packages/*), skipping
# generated files (*.g.dart, *.freezed.dart, ...), build output and hidden folders. The line length
# comes from formatter.page_width in analysis_options.yaml. `--check` changes nothing and fails when
# a file is not formatted (CI).
set -euo pipefail

flags=()
if [ "${1:-}" = "--check" ]; then
  flags=(--output=none --set-exit-if-changed)
fi

folders=()
for folder in lib test integration_test tool packages; do
  if [ -d "$folder" ]; then folders+=("$folder"); fi
done

find "${folders[@]}" -name '*.dart' ! -name '*.*.dart' -not -path '*/build/*' -not -path '*/.*/*' \
  -exec dart format ${flags[@]+"${flags[@]}"} {} +
