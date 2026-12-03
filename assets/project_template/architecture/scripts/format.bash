#!/bin/bash
# Format lib/ and test/ of the app and of every package (packages/*), skipping generated files
# (*.g.dart, *.freezed.dart, ...) and build output. The line length comes from formatter.page_width
# in analysis_options.yaml.
set -euo pipefail

find lib test packages -name '*.dart' ! -name '*.*.dart' -not -path '*/build/*' -exec dart format {} +
