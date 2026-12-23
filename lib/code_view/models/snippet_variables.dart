import 'package:path/path.dart' as p;

/// The variables a snippet inserted into the file at [path] at [now] can use, named as in VS Code.
Map<String, String> snippetVariables(String path, DateTime now) => <String, String>{
  'TM_FILENAME': p.basename(path),
  'TM_FILENAME_BASE': p.basenameWithoutExtension(path),
  'TM_DIRECTORY': p.dirname(path),
  'CURRENT_YEAR': '${now.year}',
  'CURRENT_MONTH': _twoDigits(now.month),
  'CURRENT_DATE': _twoDigits(now.day),
};

String _twoDigits(int value) => '$value'.padLeft(2, '0');
