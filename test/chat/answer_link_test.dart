import 'package:flutter_code_agent/chat/models/answer_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a heading of a file is the file', () {
    final link = AnswerLink.parse('README.md#setup', projectRoot: '/p')! as FileLink;
    expect((link.path, link.line), ('/p/README.md', null));
    expect(AnswerLink.parse('#setup', projectRoot: '/p'), isNull);
  });

  (String, int?)? file(String href) => switch (AnswerLink.parse(href, projectRoot: '/work/shop')) {
    FileLink(:final path, :final line) => (path, line),
    _ => null,
  };

  test('pages and addresses of mail go out of the app', () {
    for (final href in <String>[
      'https://dart.dev/a?b=1#c',
      'http://localhost:8080',
      'mailto:a@b.c',
    ]) {
      expect(
        AnswerLink.parse(href, projectRoot: '/work/shop'),
        isA<WebLink>().having((link) => '${link.url}', 'url', href),
      );
    }
  });

  test('a file of the project, with its line in every way agents write it', () {
    expect(file('lib/a.dart'), ('/work/shop/lib/a.dart', null));
    expect(file('./lib/a.dart'), ('/work/shop/lib/a.dart', null));
    expect(file('lib/a.dart:12'), ('/work/shop/lib/a.dart', 12));
    expect(file('lib/a.dart:12:5'), ('/work/shop/lib/a.dart', 12));
    expect(file('lib/a.dart:12-20'), ('/work/shop/lib/a.dart', 12));
    expect(file('lib/a.dart#L12'), ('/work/shop/lib/a.dart', 12));
    expect(file('lib/a.dart#L12-L20'), ('/work/shop/lib/a.dart', 12));
    expect(file('pubspec.yaml:3'), ('/work/shop/pubspec.yaml', 3));
    expect(file('/work/shop/lib/a.dart:7'), ('/work/shop/lib/a.dart', 7));
    expect(file('file:///work/shop/lib/a.dart#L7'), ('/work/shop/lib/a.dart', 7));
    expect(file('lib/my%20file.dart'), ('/work/shop/lib/my file.dart', null));
    expect(file('lib/100%.md'), ('/work/shop/lib/100%.md', null));
    expect(file('lib/a.dart:0'), ('/work/shop/lib/a.dart', null));
  });

  test('nothing outside the project, and no other schemes', () {
    for (final href in <String>[
      '',
      '#heading',
      '..',
      '.',
      '../other/a.dart',
      'lib/../../other/a.dart',
      '/etc/passwd',
      '/work/shop2/a.dart',
      'file:///etc/passwd',
      'file://host/work/shop/a.dart',
      'javascript:alert(1)',
      'vscode://file/work/shop/a.dart',
      'x-apple.systempreferences:com.apple',
      'https:',
      'https:///a',
    ]) {
      expect(AnswerLink.parse(href, projectRoot: '/work/shop'), isNull, reason: href);
    }
  });

  test('inline code is a path only when it looks like one', () {
    for (final code in <String>[
      'lib/a.dart',
      'lib/a.dart:12',
      'a.dart:12',
      './tool/build.sh',
      '/work/shop/lib/a.dart',
      'ios/Runner/Info.plist',
      'packages/my-app/pubspec.yaml#L3',
    ]) {
      expect(isFilePath(code), isTrue, reason: code);
    }
    for (final code in <String>[
      'a.dart',
      'final',
      'lib/',
      'lib/widgets',
      'and/or',
      'dart run lib/a.dart',
      'https://dart.dev/a.dart',
      'package:shop/a.dart',
      'lib/*.dart',
      'foo.bar:12',
      '',
    ]) {
      expect(isFilePath(code), isFalse, reason: code);
    }
  });
}
