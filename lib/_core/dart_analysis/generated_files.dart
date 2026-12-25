/// Which Dart files a generator writes.
library;

import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:path/path.dart' as p;

const List<String> _endings = <String>[
  '.g.dart',
  '.freezed.dart',
  '.gr.dart',
  '.config.dart',
  '.mocks.dart',
  '.gen.dart',
];

/// Whether a generator wrote the Dart file [path]: told by its ending, or by a folder `generated`
/// it is in. With [root] the folders above the project do not count.
bool isGeneratedDartFile(String path, {String? root}) {
  if (_endings.any(path.endsWith)) return true;
  final inProject = root != null && p.isWithin(root, path) ? p.relative(path, from: root) : path;
  return isDartFile(path) && p.split(p.dirname(inProject)).contains('generated');
}
