import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the server knows Dart files and pubspec.yaml in any folder', () {
    for (final path in <String>['/p/lib/a.dart', '/p/pubspec.yaml', '/p/packages/x/pubspec.yaml']) {
      expect(isAnalyzedFile(path), isTrue, reason: path);
    }
    for (final path in <String>[
      '/p/analysis_options.yaml',
      '/p/my_pubspec.yaml',
      '/p/pubspec.yaml.bak',
      '/p/a.dart.txt',
    ]) {
      expect(isAnalyzedFile(path), isFalse, reason: path);
    }
  });

  test('tells a Dart file and a pubspec apart, with their languages', () {
    expect(isDartFile('/p/lib/a.dart'), isTrue);
    expect(isDartFile('/p/pubspec.yaml'), isFalse);
    expect(isPubspec('/p/pubspec.yaml'), isTrue);
    expect(isPubspec('/p/lib/a.dart'), isFalse);
    expect(lspLanguageOf('/p/lib/a.dart'), 'dart');
    expect(lspLanguageOf('/p/pubspec.yaml'), 'yaml');
  });
}
