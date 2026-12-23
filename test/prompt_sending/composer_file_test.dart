import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/models/prompt_attachment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const home = '/Users/me';

  group('label', () {
    test('a long name is cut in the middle, the home folder is ~', () {
      final label = composerFileLabel(
        '/Users/me/Desktop/Снимок экрана — 2026-11-04 в 15.53.33.heic',
        home: home,
      );

      expect(label, startsWith('~/Desktop/Снимок экрана'));
      expect(label, endsWith('15.53.33.heic'));
      expect(label, contains('…'));
      expect(label.split('/').last.length, lessThanOrEqualTo(composerFileNameLength));
    });

    test('a short name stays whole', () {
      expect(composerFileLabel('/Users/me/notes.txt', home: home), '~/notes.txt');
    });

    test('a path outside the home folder stays absolute', () {
      expect(composerFileLabel('/opt/data/a.csv', home: home), '/opt/data/a.csv');
    });

    test('a folder ends with /', () {
      expect(composerFileLabel('/Users/me/Downloads', home: home, folder: true), '~/Downloads/');
    });
  });

  group('badge', () {
    test('is the extension in capitals', () {
      expect(const ComposerFile(path: '/x/a.heic').badge, 'HEIC');
      expect(const ComposerFile(path: '/x/Report.Final.PDF').badge, 'PDF');
    });

    test('is null without an extension or for a folder', () {
      expect(const ComposerFile(path: '/x/Makefile').badge, isNull);
      expect(const ComposerFile(path: '/x/dir.v2', folder: true).badge, isNull);
    });
  });

  group('attachment', () {
    test('a file is a link to its path', () {
      expect(
        const ComposerFile(path: '/Users/me/Desktop/a b.heic').toAttachment(),
        const PromptFileLink('/Users/me/Desktop/a b.heic'),
      );
    });

    test('a folder is a link to a folder', () {
      expect(
        const ComposerFile(path: '/Users/me/Downloads', folder: true).toAttachment(),
        const PromptFileLink('/Users/me/Downloads', folder: true),
      );
    });

    test('fromUri reads a card back, a folder by its trailing /', () {
      expect(
        ComposerFile.fromUri('file:///Users/me/Desktop/a%20b.heic'),
        const ComposerFile(path: '/Users/me/Desktop/a b.heic'),
      );
      expect(
        ComposerFile.fromUri('file:///Users/me/Downloads/'),
        const ComposerFile(path: '/Users/me/Downloads', folder: true),
      );
      expect(ComposerFile.fromUri('https://example.com/a'), isNull);
    });
  });

  group('the cards of a sent message', () {
    test('are the links its text does not @mention', () {
      expect(
        attachedFiles('look at @lib/main.dart and these', <String>[
          'file:///work/app/lib/main.dart',
          'file:///Users/me/Desktop/shot.heic',
        ]),
        const <ComposerFile>[ComposerFile(path: '/Users/me/Desktop/shot.heic')],
      );
    });
  });
}
