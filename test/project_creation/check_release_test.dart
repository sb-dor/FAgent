import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../assets/project_template/architecture/tool/dart/check_release.dart';

/// The check of `make check-release`, on projects, git repositories and builds made here. The keys
/// are put together from pieces: whole ones would look like leaked keys to GitHub and to the check.
void main() {
  String key(String start, String rest) => '$start$rest';
  final stripe = key('sk_', 'live_a1B2c3D4e5F6g7H8i9J0');
  final google = key('AIza', 'SyA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q');
  const body = 'MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQC7';

  late Directory root;

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('check_release').resolveSymbolicLinksSync(),
    );
    addTearDown(() => root.deleteSync(recursive: true));
  });

  File write(String path, Object content) {
    final file = File(p.joinAll(<String>[root.path, ...path.split('/')]));
    file.parent.createSync(recursive: true);
    content is String
        ? file.writeAsStringSync(content)
        : file.writeAsBytesSync(content as List<int>);
    return file;
  }

  void git(List<String> arguments) {
    final result = Process.runSync('git', <String>[
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      '-c',
      'commit.gpgsign=false',
      ...arguments,
    ], workingDirectory: root.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  void commit(String message) {
    git(const <String>['add', '-A']);
    git(<String>['commit', '-q', '-m', message]);
  }

  Uint8List zip(Map<String, String> files) {
    final archive = Archive();
    for (final MapEntry(:key, :value) in files.entries) {
      archive.addFile(ArchiveFile.bytes(key, latin1.encode(value)));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  /// What the check says of the project in [root].
  Future<(int, String)> check({List<String> arguments = const <String>[]}) async {
    final out = StringBuffer();
    final code = await checkRelease(arguments, root: root.path, out: out);
    return (code, '$out');
  }

  group('secretsIn', () {
    test('finds keys that must stay on a server', () {
      final service = base64Url.encode(utf8.encode('{"role":"service_role"}')).replaceAll('=', '');
      for (final (name, text) in <(String, String)>[
        ('Stripe', stripe),
        ('Anthropic', key('sk-', 'ant-api03-a1B2c3D4e5F6g7H8i9J0k1L2')),
        ('OpenAI', key('sk-', 'proj-a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6')),
        ('GitHub', key('ghp', '_a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6q7R8')),
        ('Slack', key('xoxb', '-123456789012-a1B2c3D4e5F6')),
        ('AWS', key('AKIA', 'Z7Q3M5N8P2R4T6V9')),
        ('Google OAuth', key('GOCSPX', '-a1B2c3D4e5F6g7H8i9J0k1L2m3N4')),
        ('Telegram', key('123456789:', 'AAa1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6q')),
        ('Supabase', 'eyJhbGciOiJIUzI1NiJ9.$service.c2lnbmF0dXJl'),
        ('Private key', key('-----BEGIN ', 'PRIVATE KEY-----\n$body')),
        ('Private key', key('"private_key": "-----BEGIN ', 'PRIVATE KEY-----\\n$body')),
        ('Database', key('postgres', '://app:s3cr3tPassw0rd@db.example.com/shop')),
      ]) {
        final found = secretsIn("const key = '$text';").toList();
        expect(found, hasLength(1), reason: text);
        expect(found.single.kind.name, contains(name));
        expect(found.single.kind.isPublic, isFalse);
      }
    });

    test('a Google API key is to be restricted, not removed', () {
      expect(secretsIn('key: $google').single.kind.isPublic, isTrue);
    });

    test('leaves look-alikes', () {
      final anon = base64Url.encode(utf8.encode('{"role":"anon"}')).replaceAll('=', '');
      for (final text in <String>[
        key('sk_', 'live_xxxxxxxxxxxxxxxxxxxxxxxx'),
        key('pk_', 'live_a1B2c3D4e5F6g7H8i9J0'),
        'sk-learn and the task-a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6',
        key('AKIA', 'IOSFODNN7EXAMPLE'),
        'eyJhbGciOiJIUzI1NiJ9.$anon.c2lnbmF0dXJl',
        "startsWith('-----BEGIN PRIVATE KEY-----')",
        'postgres://postgres:postgres@localhost:5432/test',
        r'postgres://$user:$password@$host/shop',
      ]) {
        expect(secretsIn(text), isEmpty, reason: text);
      }
    });
  });

  test('isSecretFile knows the files that hold secrets', () {
    for (final path in <String>[
      '.env',
      'assets/.env.production',
      'android/key.properties',
      'android/app/upload.jks',
      'release.keystore',
      'AuthKey_AB12.p8',
      'certificate.p12',
      'serviceAccountKey.json',
      'shop-firebase-adminsdk-x1.json',
      'lib/env.g.dart',
    ]) {
      expect(isSecretFile(path), isTrue, reason: path);
    }
    for (final path in <String>[
      '.env.example',
      'android/app/debug.keystore',
      'android/app/google-services.json',
      'lib/environment.dart',
      'config/production.json',
    ]) {
      expect(isSecretFile(path), isFalse, reason: path);
    }
  });

  group('checkRelease', () {
    /// A clean repository with a clean obfuscated APK.
    void clean() {
      git(const <String>['init', '-q']);
      write('pubspec.yaml', 'name: shop_app\n');
      write('.gitignore', 'build/\n.env\n');
      commit('first');
      write(
        'build/app/outputs/flutter-apk/app-release.apk',
        zip(const <String, String>{'lib/arm64-v8a/libapp.so': 'aB cD package:flutter/a.dart'}),
      );
    }

    test('passes a clean project with an obfuscated build', () async {
      clean();
      final (code, out) = await check();
      expect(code, 0, reason: out);
      expect(out, contains('app-release.apk'));
      expect(out, contains('No secrets found'));
    });

    test('names the file and the line of a key, never the whole key', () async {
      clean();
      write('lib/pay.dart', "\n\nconst key = '$stripe';\n");
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('lib/pay.dart:3'));
      expect(out, contains('Stripe'));
      expect(out, isNot(contains(stripe)));
    });

    test('a git-ignored file is not in the project, but in the build it is', () async {
      clean();
      write('.env', 'KEY=$stripe\n');
      expect((await check()).$1, 0);
      write(
        'build/app/outputs/flutter-apk/app-release.apk',
        zip(const <String, String>{'assets/flutter_assets/.env': 'KEY=1'}),
      );
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('app-release.apk: assets/flutter_assets/.env'));
    });

    test('finds a key and a file deleted long ago in the git history', () async {
      clean();
      write('lib/pay.dart', "const key = '$stripe';\n");
      write('android/key.properties', 'storePassword=1\n');
      commit('oops');
      File(p.join(root.path, 'lib', 'pay.dart')).deleteSync();
      File(p.join(root.path, 'android', 'key.properties')).deleteSync();
      commit('remove');
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('git history: lib/pay.dart'));
      expect(out, contains('git history: android/key.properties'));
      expect(out, contains('revoke'));
    });

    test('an allowed finding passes, by its code from the report', () async {
      clean();
      write('lib/pay.dart', "const key = '$stripe';\n");
      final id = RegExp(r'\[([0-9a-f]{8})\]').firstMatch((await check()).$2)!.group(1)!;
      write(allowedFile, '# Revoked on 2026-12-01.\n$id the old test shop\n');
      expect((await check()).$1, 0);
    });

    test('a Google API key is a note and does not fail', () async {
      clean();
      write('android/app/google-services.json', '{"current_key": "$google"}');
      final (code, out) = await check();
      expect(code, 0);
      expect(out, contains('google-services.json:1'));
      expect(out, contains('restrict'));
    });

    test('a key inside compiled code is found, a build without --obfuscate too', () async {
      clean();
      final names = <String>[
        for (var i = 0; i < 200; i++) 'package:flutter/src/widgets/file_$i.dart',
      ].join('\u0000');
      write(
        'build/app/outputs/bundle/release/app-release.aab',
        zip(<String, String>{'base/lib/arm64-v8a/libapp.so': '\u0000$stripe\u0000$names'}),
      );
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('app-release.aab: base/lib/arm64-v8a/libapp.so'));
      expect(out, contains('Stripe'));
      expect(out, contains('--obfuscate'));
    });

    test('an Android build signed with the debug key is found', () async {
      clean();
      // How a certificate holds the name: its type, its length (13) and the text.
      const debugKey = '\u0013\u000dAndroid Debug';
      const bundle = 'build/app/outputs/bundle/release/app-release.aab';
      write(bundle, zip(const <String, String>{'META-INF/UPLOAD.RSA': '\u0013\u000bShop Upload'}));
      expect((await check()).$1, 0);

      write(bundle, zip(const <String, String>{'META-INF/ANDROIDD.RSA': debugKey}));
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('app-release.aab: META-INF/ANDROIDD.RSA'));
      expect(out, contains('debug key'));
      File(p.join(root.path, bundle)).deleteSync();

      // An .apk has its signature between the files and the list of them.
      final apk = File(p.join(root.path, 'build/app/outputs/flutter-apk/app-release.apk'));
      final bytes = apk.readAsBytesSync();
      final end = ByteData.sublistView(bytes, bytes.length - 22);
      final list = end.getUint32(16, Endian.little);
      end.setUint32(16, list + debugKey.length, Endian.little);
      apk.writeAsBytesSync(<int>[...bytes.take(list), ...debugKey.codeUnits, ...bytes.skip(list)]);
      expect((await check()).$2, contains('debug key'));
    });

    test('source maps of the app are not deployed; those of Flutter are its own', () async {
      clean();
      write('build/web/flutter.js.map', '{}');
      write('build/web/main.dart.js', '');
      expect((await check()).$1, 0);
      write('build/web/main.dart.js.map', '{}');
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('build/web: main.dart.js.map'));
    });

    test('debug builds are not checked, and no release build is a failure', () async {
      clean();
      File(p.join(root.path, 'build/app/outputs/flutter-apk/app-release.apk')).deleteSync();
      write('build/app/outputs/flutter-apk/app-debug.apk', zip(const <String, String>{'.env': ''}));
      final (code, out) = await check();
      expect(code, 1);
      expect(out, contains('No release build'));
      expect((await check(arguments: const <String>['--no-build'])).$1, 0);
    });

    test('--app takes the builds of one app of a monorepo', () async {
      clean();
      File(p.join(root.path, 'build/app/outputs/flutter-apk/app-release.apk')).deleteSync();
      write('apps/desktop/build/linux/x64/release/bundle/data/flutter_assets/.env', 'A=1');
      final (code, out) = await check(arguments: const <String>['--app=apps/desktop']);
      expect(code, 1);
      expect(out, contains('flutter_assets/.env'));
    });

    test('a path checks that build alone', () async {
      clean();
      final ipa = write('out/Shop.ipa', zip(const <String, String>{'Payload/a.p8': 'x'}));
      final (code, out) = await check(arguments: <String>[ipa.path]);
      expect(code, 1);
      expect(out, contains('Payload/a.p8'));
      expect(out, isNot(contains('app-release.apk')));
      expect((await check(arguments: const <String>['nowhere.apk'])).$1, 64);
      expect((await check(arguments: const <String>['--what'])).$1, 64);
    });

    test('without git the files are checked and the history is said to be missing', () async {
      write('pubspec.yaml', 'name: shop_app\n');
      write('lib/pay.dart', "const key = '$stripe';\n");
      final (code, out) = await check(arguments: const <String>['--no-build']);
      expect(code, 1);
      expect(out, contains('lib/pay.dart:1'));
      expect(out, contains('Not a git repository'));
    });
  });
}
