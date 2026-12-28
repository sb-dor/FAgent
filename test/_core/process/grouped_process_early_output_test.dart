import 'dart:io';

import 'package:flutter_code_agent/_core/process/grouped_process.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('what a process says before somebody listens is not lost', () async {
    final process = await GroupedProcess.start('/bin/sh', const <String>[
      '-c',
      'echo one >&2; echo two >&2; exit 3',
    ], environment: Platform.environment);
    await process.exitCode;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final lines = <String>[];
    await process.stderrLines
        .listen(lines.add)
        .asFuture<void>()
        .timeout(const Duration(seconds: 2));
    expect(lines, <String>['one', 'two']);
  });
}
