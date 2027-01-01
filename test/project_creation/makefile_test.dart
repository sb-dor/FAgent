import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The Makefiles of new projects, run by the real `make` in a folder where `flutter` and `dart` are
/// scripts that write down their arguments and put an empty build where the real one would.
void main() {
  for (final (:name, :template, :app) in const <({String name, String template, String app})>[
    (name: 'one app', template: 'architecture', app: ''),
    (name: 'monorepo', template: 'monorepo', app: 'apps/shop/'),
  ]) {
    group(name, () {
      late Directory root;
      final config = app.isEmpty ? 'config' : '../../config';

      File write(String path, String text) => File(p.join(root.path, path))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);

      void writeTool(String name, String script) {
        final file = write('bin/$name', '#!/bin/bash\n$script');
        Process.runSync('chmod', <String>['+x', file.path]);
      }

      setUp(() {
        root = Directory(
          Directory.systemTemp.createTempSync('makefile').resolveSymbolicLinksSync(),
        );
        addTearDown(() => root.deleteSync(recursive: true));
        File('assets/project_template/$template/Makefile').copySync(p.join(root.path, 'Makefile'));
        write('${app}lib/main.dart', '');
        write('${app}pubspec.yaml', 'name: shop\nversion: 1.2.3+4\n');
        write('scripts/generate.bash', '');
        writeTool('flutter', r'''
echo "flutter $*" >> "$LOG"
for argument in "$@"; do
  case "$argument" in --split-debug-info=*) symbols="${argument#*=}" ;; esac
done
if [ "$1 $2" = "build appbundle" ]; then
  mkdir -p build/app/outputs/bundle/release "$symbols"
  touch build/app/outputs/bundle/release/app-release.aab "$symbols/app.symbols"
elif [ "$1 $2" = "build ipa" ]; then
  mkdir -p build/ios/ipa "$symbols"
  touch build/ios/ipa/shop.ipa "$symbols/app.symbols"
fi
''');
        writeTool('dart', r'''
echo "dart $*" >> "$LOG"
exit "${CHECK_EXIT:-0}"
''');
      });

      ({int exitCode, String output, List<String> calls}) make(
        List<String> arguments, {
        Map<String, String> environment = const <String, String>{},
      }) {
        final log = write('calls.log', '');
        final result = Process.runSync(
          'make',
          arguments,
          workingDirectory: root.path,
          environment: <String, String>{
            'PATH': '${p.join(root.path, 'bin')}:${Platform.environment['PATH']}',
            'LOG': log.path,
            'HOME': p.join(root.path, 'home'),
            ...environment,
          },
        );
        return (
          exitCode: result.exitCode,
          output: '${result.stdout}${result.stderr}',
          calls: log.readAsLinesSync(),
        );
      }

      bool exists(String path) => File(p.join(root.path, app, path)).existsSync();

      test('runs with the development config and builds with the production one', () {
        write('config/development.json', '{}');
        write('config/production.json', '{}');

        final development =
            '--dart-define=ENVIRONMENT=development '
            '--dart-define-from-file=$config/development.json';
        expect(make(const <String>['run']).calls, <String>[
          'flutter pub get',
          'flutter run $development',
        ]);
        expect(
          make(const <String>['build-apk']).calls.last,
          allOf(
            contains('--dart-define=ENVIRONMENT=production'),
            contains('--dart-define-from-file=$config/production.json'),
            contains('--obfuscate'),
          ),
        );
      });

      test('ENV picks another config', () {
        write('config/staging.json', '{}');

        for (final target in const <String>['run', 'build-apk', 'build-web']) {
          expect(
            make(<String>[target, 'ENV=staging']).calls.join('\n'),
            contains('--dart-define-from-file=$config/staging.json'),
            reason: target,
          );
        }
      });

      test('runs and builds without a config, but not with an ENV that has none', () {
        expect(make(const <String>['run']).exitCode, 0);
        expect(make(const <String>['build-apk']).exitCode, 0);

        for (final target in const <String>['run', 'build-apk']) {
          final run = make(<String>[target, 'ENV=prodction']);
          expect(run.exitCode, isNot(0), reason: target);
          expect(run.output, contains('There is no config/prodction.json'));
          expect(run.calls.where((call) => !call.contains('pub get')), isEmpty);
        }
        // Targets that need no config do not look for it: a shell may have its own ENV.
        final get = make(const <String>['get'], environment: const <String, String>{'ENV': '/x'});
        expect(get.exitCode, 0, reason: get.output);
      });

      test('DEVICE picks the device', () {
        expect(make(const <String>['run', 'DEVICE=chrome']).calls.last, contains(' -d chrome'));
        expect(make(const <String>['run']).calls.last, isNot(contains(' -d ')));
      });

      test('TEST runs one test file', () {
        expect(
          make(const <String>['test', 'TEST=test/home/home_test.dart']).calls.last,
          'flutter test --no-pub test/home/home_test.dart',
        );
      });

      test('release builds, checks and collects both store builds with their symbols', () {
        write('config/production.json', '{"API_BASE_URL": "https://api.shop.test"}');

        final run = make(const <String>['release']);

        expect(run.exitCode, 0, reason: run.output);
        final calls = run.calls.where((call) => call != 'flutter pub get');
        expect(calls.map((call) => call.split(' ').take(3).join(' ')), <String>[
          'flutter build appbundle',
          'dart tool/dart/check_release.dart ${app}build/app/outputs/bundle/release/app-release.aab',
          'flutter build ipa',
          'dart tool/dart/check_release.dart ${app}build/ios/ipa/shop.ipa',
        ]);
        expect(exists('build/release/1.2.3+4/app-release.aab'), isTrue);
        expect(exists('build/release/1.2.3+4/shop.ipa'), isTrue);
        expect(exists('build/release/1.2.3+4/symbols/android/app.symbols'), isTrue);
        expect(exists('build/release/1.2.3+4/symbols/ios/app.symbols'), isTrue);
      });

      test('release keeps the symbols outside the project, those of an older build too', () {
        write('config/production.json', '{"API_BASE_URL": "https://api.shop.test"}');
        write('${app}build/app/outputs/mapping/release/mapping.txt', 'java names');
        final kept = Directory(p.join(root.path, 'home/symbols/shop/1.2.3+4'));
        List<String> names() => <String>[
          for (final entity in kept.listSync()) p.basename(entity.path),
        ]..sort();

        final run = make(const <String>['release']);

        expect(run.exitCode, 0, reason: run.output);
        expect(run.output, contains(p.join(kept.path, 'android')));
        expect(names(), <String>['android', 'ios']);
        for (final file in const <String>[
          'android/app.symbols',
          'android/mapping.txt',
          'android/build.txt',
          'ios/app.symbols',
        ]) {
          expect(File(p.join(kept.path, file)).existsSync(), isTrue, reason: file);
        }

        make(const <String>['release-android']);

        expect(names(), <Object>['android', startsWith('android-20'), 'ios']);
      });

      test('SYMBOLS_DIR names another folder for the symbols', () {
        write('config/production.json', '{"API_BASE_URL": "https://api.shop.test"}');
        final folder = p.join(root.path, 'my keys');

        final run = make(<String>['release-ios', 'SYMBOLS_DIR=$folder']);

        expect(run.exitCode, 0, reason: run.output);
        expect(File(p.join(folder, 'shop/1.2.3+4/ios/app.symbols')).existsSync(), isTrue);
      });

      test('release stops without a filled config', () {
        final missing = make(const <String>['release-android']);
        expect(missing.exitCode, isNot(0));
        expect(missing.output, contains('There is no config/production.json'));
        expect(missing.calls, isEmpty);

        write('config/production.json', '{\n  "API_BASE_URL": "",\n  "DATABASE_NAME": "shop"\n}');
        final empty = make(const <String>['release-ios']);
        expect(empty.exitCode, isNot(0));
        expect(empty.output, contains('config/production.json has empty values'));
        expect(empty.output, contains('API_BASE_URL'));
        expect(empty.output, isNot(contains('DATABASE_NAME')));
        expect(empty.calls, isEmpty);
      });

      test('release-android stops when the release is signed with the debug key', () {
        write('config/production.json', '{"API_BASE_URL": "https://api.shop.test"}');
        for (final (file, line) in const <(String, String)>[
          ('build.gradle.kts', 'signingConfig = signingConfigs.getByName("debug")'),
          ('build.gradle', 'signingConfig = signingConfigs.debug'),
        ]) {
          final gradle = write('${app}android/app/$file', 'release {\n    $line\n}\n');
          final run = make(const <String>['release-android']);
          expect(run.exitCode, isNot(0), reason: file);
          expect(run.output, contains('debug key'));
          expect(run.calls, isEmpty);

          gradle.writeAsStringSync('release {\n    // $line\n}\n');
          expect(make(const <String>['release-android']).exitCode, 0, reason: 'a comment in $file');
          gradle.deleteSync();
        }
      });

      test('a build that fails the check is not collected', () {
        write('config/production.json', '{"API_BASE_URL": "https://api.shop.test"}');

        final run = make(
          const <String>['release-android'],
          environment: const <String, String>{'CHECK_EXIT': '1'},
        );

        expect(run.exitCode, isNot(0));
        expect(exists('build/release/1.2.3+4/app-release.aab'), isFalse);
      });

      test('help lists every target with a description', () {
        final help = make(const <String>['help']).output;
        for (final target in const <String>['release-android', 'release-ios', 'upgrade-major']) {
          expect(help, contains(target));
        }
      });
    }, skip: Platform.isWindows ? 'make is not on Windows by default' : false);
  }
}
