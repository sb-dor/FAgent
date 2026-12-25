import 'package:flutter_code_agent/_core/dart_analysis/generated_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('files of the generators are told by their ending', () {
    for (final name in <String>[
      'box.g.dart',
      'box.freezed.dart',
      'router.gr.dart',
      'injection.config.dart',
      'box_test.mocks.dart',
      'assets.gen.dart',
    ]) {
      expect(isGeneratedDartFile('/p/lib/$name'), isTrue, reason: name);
    }
  });

  test('and by a folder called generated, at any depth', () {
    expect(isGeneratedDartFile('/p/lib/l10n/generated/l10n.dart'), isTrue);
    expect(isGeneratedDartFile('/p/generated/intl/messages_en.dart'), isTrue);
  });

  test('others are written by hand', () {
    for (final path in <String>[
      '/p/lib/box.dart',
      '/p/lib/g.dart',
      '/p/lib/config.dart',
      '/p/lib/generated.dart',
      '/p/lib/not_generated/box.dart',
      '/p/lib/box.g.dart.txt',
      '/p/lib/generated/notes.md',
    ]) {
      expect(isGeneratedDartFile(path), isFalse, reason: path);
    }
  });

  test('a folder above the project tells nothing', () {
    expect(isGeneratedDartFile('/generated/app/lib/box.dart', root: '/generated/app'), isFalse);
    expect(isGeneratedDartFile('/generated/app/lib/box.g.dart', root: '/generated/app'), isTrue);
    expect(isGeneratedDartFile('/generated/app/generated/a.dart', root: '/generated/app'), isTrue);
  });
}
