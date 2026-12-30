import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the language map picks dart, yaml, Podfile ruby, unknown plaintext', () {
    expect(codeLanguageOf('/p/lib/main.dart'), 'dart');
    expect(codeLanguageOf('/p/pubspec.yaml'), 'yaml');
    expect(codeLanguageOf('/p/analysis_options.yml'), 'yaml');
    expect(codeLanguageOf('/p/lib/l10n/app_en.arb'), 'json');
    expect(codeLanguageOf('/p/ios/Podfile'), 'ruby');
    expect(codeLanguageOf('/p/android/app/build.gradle.kts'), 'kotlin');
    expect(codeLanguageOf('/p/macos/Runner/AppDelegate.SWIFT'), 'swift');
    expect(codeLanguageOf('/p/LICENSE'), 'plaintext');
    expect(codeLanguageOf('/p/notes.unknown'), 'plaintext');
  });

  test('a fence names its language in many ways', () {
    expect(codeLanguageNamed('dart'), 'dart');
    expect(codeLanguageNamed('Dart'), 'dart');
    expect(codeLanguageNamed('shell'), 'bash');
    expect(codeLanguageNamed('yml'), 'yaml');
    expect(codeLanguageNamed('html'), 'xml');
    expect(codeLanguageNamed('lib/main.dart'), 'dart');
    expect(codeLanguageNamed('mermaid'), 'plaintext');
    expect(codeLanguageNamed(''), 'plaintext');
    expect(codeLanguageNamed(null), 'plaintext');
  });

  test('every language has a highlight mode', () {
    for (final path in <String>['a.dart', 'a.yaml', 'Podfile', 'a.toml', 'a.html', 'x']) {
      expect(codeModes, contains(codeLanguageOf(path)));
    }
    for (final name in codeModes.keys) {
      expect(codeLanguageNamed(name), name);
    }
  });
}
