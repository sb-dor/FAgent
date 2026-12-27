// Looks for secrets before a release: in the project's files, in its git history and inside the
// release builds. It also reports a build made without --obfuscate and source maps that would be
// deployed with a web build. Run it after the build, before the upload:
//
//   dart tool/dart/check_release.dart                  every release build in build/
//   dart tool/dart/check_release.dart app-release.apk  this build instead (.apk, .aab, .ipa, folder)
//   dart tool/dart/check_release.dart --app=apps/shop  the builds of one app of a monorepo
//   dart tool/dart/check_release.dart --no-build       the project and its history only
//
// It exits with 1 when something must be fixed. It knows the formats of common keys, not every
// secret: the list in docs/rules/security.md ("Before a release") covers the rest.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Findings that are known and settled (a revoked key that stays in the git history), a line each:
/// the code from the report, then the reason. Lines that start with `#` are comments.
const String allowedFile = 'tool/dart/check_release_allowed.txt';

/// A kind of key and how it looks.
typedef SecretKind = ({String name, RegExp pattern, bool isPublic});

/// A key in a text: its kind, its value and where it starts.
typedef Secret = ({SecretKind kind, String value, int offset});

SecretKind _secret(String name, String pattern) =>
    (name: name, pattern: RegExp(pattern), isPublic: false);

/// The keys that belong on a server, and the Google API key, which an app may hold: `isPublic`.
final List<SecretKind> secretKinds = <SecretKind>[
  _secret('Private key', r'-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----(?:\\n|\s)*[A-Za-z0-9+/]{40}'),
  _secret('Stripe secret key', r'\b[sr]k_live_[A-Za-z0-9]{16,}'),
  _secret('Stripe webhook secret', r'\bwhsec_[A-Za-z0-9]{24,}'),
  _secret('Anthropic API key', r'(?<![\w-])sk-ant-[\w-]{20,}'),
  _secret(
    'OpenAI or OpenRouter API key',
    r'(?<![\w-])sk-(?:(?:proj|svcacct|admin)-[\w-]{32,}|or-v1-[0-9a-f]{40,}|[A-Za-z0-9]{32,})',
  ),
  _secret('GitHub token', r'\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_\w{40,})'),
  _secret('GitLab token', r'\bglpat-[\w-]{20,}'),
  _secret('npm token', r'\bnpm_[A-Za-z0-9]{36}'),
  _secret('Hugging Face token', r'\bhf_[A-Za-z0-9]{34,}'),
  _secret('Slack token', r'\bxox[abeoprs]-[A-Za-z0-9-]{20,}'),
  _secret('Telegram bot token', r'\b\d{8,10}:AA[\w-]{33}'),
  _secret('SendGrid API key', r'\bSG\.[\w-]{22}\.[\w-]{43}'),
  _secret('AWS access key', r'\b(?:AKIA|ASIA)[0-9A-Z]{16}\b'),
  _secret('Google OAuth client secret', r'\bGOCSPX-[\w-]{28}'),
  _secret('Supabase secret key', r'\bsb_secret_[\w-]{20,}'),
  // Only a token with the role `service_role`; see _isReal.
  _secret('Supabase service_role key', r'\beyJ[\w-]+\.eyJ[\w-]+\.[\w-]+'),
  _secret(
    'Database URL with a password',
    r'\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|rediss?)://[^\s:/@]*:[^\s:/@${}<>]+@'
        r'(?!localhost|127\.0\.0\.1)[\w.-]+',
  ),
  (name: 'Google API key', pattern: RegExp(r'\bAIza[\w-]{35}'), isPublic: true),
];

/// The keys in [text]; placeholders such as `sk_live_xxxxxxxx` are left out.
Iterable<Secret> secretsIn(String text) sync* {
  for (final kind in secretKinds) {
    for (final match in kind.pattern.allMatches(text)) {
      final value = match[0]!;
      if (_isReal(kind, value)) yield (kind: kind, value: value, offset: match.start);
    }
  }
}

bool _isReal(SecretKind kind, String value) {
  if (value.contains('EXAMPLE')) return false;
  if (value.startsWith('eyJ')) {
    try {
      final part = base64Url.normalize(value.split('.')[1]);
      final Object? payload = jsonDecode(utf8.decode(base64Url.decode(part)));
      return payload is Map && payload['role'] == 'service_role';
    } on FormatException {
      return false;
    }
  }
  if (value.contains('://')) return true;
  // `xxxxxxxx` or `00000000`: a key has more than a few different characters at its end.
  return value.substring(value.length - 14).split('').toSet().length > 4;
}

/// Whether the file [path] holds secrets by its name: `.env`, a signing key or its passwords, a
/// service account.
bool isSecretFile(String path) {
  final name = path.split(RegExp(r'[/\\]')).last;
  return switch (name) {
    '.env.example' || '.env.sample' || '.env.template' || 'debug.keystore' => false,
    '.env' || 'key.properties' || 'serviceAccountKey.json' || 'env.g.dart' => true,
    _ =>
      name.startsWith('.env.') ||
          RegExp(r'\.(jks|keystore|p8|p12|pfx)$').hasMatch(name) ||
          RegExp(r'firebase-adminsdk.*\.json$').hasMatch(name),
  };
}

/// Something in the report; `id` names it in [allowedFile].
typedef _Finding = ({String id, String place, String text, bool isPublic});

Future<void> main(List<String> arguments) async {
  exitCode = await checkRelease(arguments, root: Directory.current.path, out: stdout);
}

/// Checks the project at [root] and writes the report to [out]. Returns the exit code: 0 when there
/// is nothing to fix, 1 when there is, 64 for wrong [arguments].
Future<int> checkRelease(
  List<String> arguments, {
  required String root,
  required StringSink out,
}) async {
  var app = '';
  var withBuild = true;
  final paths = <String>[];
  for (final argument in arguments) {
    if (argument == '--no-build') {
      withBuild = false;
    } else if (argument.startsWith('--app=')) {
      app = argument.substring('--app='.length);
    } else if (argument.startsWith('-')) {
      out.writeln('Unknown argument: $argument. Known: --app=<folder>, --no-build, <build>...');
      return 64;
    } else {
      final path = _isAbsolute(argument) ? argument : '$root/$argument';
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        out.writeln('There is no $argument');
        return 64;
      }
      paths.add(path);
    }
  }

  final check = _Check(root: root, out: out);
  await check.project();
  if (withBuild) {
    final builds = paths.isEmpty ? _releaseBuilds(app.isEmpty ? root : '$root/$app') : paths;
    if (builds.isEmpty) {
      check.missingBuild();
    } else {
      builds.forEach(check.build);
    }
  }
  return check.report();
}

bool _isAbsolute(String path) => path.startsWith('/') || RegExp(r'^[A-Za-z]:[/\\]').hasMatch(path);

/// The release builds `flutter build` left in [app].
List<String> _releaseBuilds(String app) {
  List<FileSystemEntity> list(String folder) {
    final directory = Directory('$app/build/$folder');
    return directory.existsSync() ? directory.listSync() : const <FileSystemEntity>[];
  }

  String name(FileSystemEntity entity) => _slashes(entity.path).split('/').last;
  bool isRelease(FileSystemEntity entity) => name(entity).toLowerCase().contains('release');

  final found = <String>[
    for (final file in list('app/outputs/flutter-apk'))
      if (name(file).endsWith('.apk') && isRelease(file)) file.path,
    for (final variant in list('app/outputs/bundle').where(isRelease))
      for (final file in Directory(variant.path).listSync())
        if (name(file).endsWith('.aab')) file.path,
    for (final file in list('ios/ipa'))
      if (name(file).endsWith('.ipa')) file.path,
    for (final variant in list('macos/Build/Products').where(isRelease))
      for (final file in Directory(variant.path).listSync())
        if (name(file).endsWith('.app')) file.path,
    for (final arch in list('windows')) '${arch.path}/runner/Release',
    for (final arch in list('linux')) '${arch.path}/release/bundle',
    '$app/build/web',
  ];
  return <String>[
    for (final path in found)
      if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) path,
  ]..sort();
}

String _slashes(String path) => path.replaceAll(r'\', '/');

/// [path] below [folder], with `/`.
String _relative(String path, String folder) {
  final full = _slashes(path);
  final start = '${_slashes(folder)}/';
  return full.startsWith(start) ? full.substring(start.length) : full;
}

final class _Check {
  _Check({required this.root, required this.out}) {
    final file = File('$root/$allowedFile');
    if (!file.existsSync()) return;
    for (final line in file.readAsLinesSync()) {
      if (!line.startsWith('#')) _allowed.add(line.trim().split(RegExp(r'\s')).first);
    }
  }

  final String root;
  final StringSink out;
  final Set<String> _allowed = <String>{};
  final List<_Finding> _findings = <_Finding>[];

  /// The ids found in the files as they are now: the history does not repeat them.
  final Set<String> _current = <String>{};
  bool _isBuildMissing = false;

  void _add(String id, String place, String text, {bool isPublic = false}) {
    if (_allowed.contains(id)) return;
    _findings.add((id: id, place: place, text: text, isPublic: isPublic));
  }

  /// Looks at one file; [place] is how the report calls it, [seen] skips what is reported already.
  void _file(
    String path,
    Uint8List bytes, {
    required String place,
    bool lines = false,
    Set<String> seen = const <String>{},
    Set<String>? found,
  }) {
    if (isSecretFile(path)) {
      final id = fingerprint(path);
      if (!seen.contains(id)) _add(id, place, 'a file that holds secrets');
      found?.add(id);
    }
    // Every byte is a character, so compiled code is searched like text.
    final text = latin1.decode(bytes);
    final values = <String>{};
    for (final secret in secretsIn(text)) {
      final id = fingerprint(secret.value);
      if (!values.add(id)) continue;
      found?.add(id);
      if (seen.contains(id)) continue;
      final line = lines ? ':${'\n'.allMatches(text.substring(0, secret.offset)).length + 1}' : '';
      _add(
        id,
        '$place$line',
        '${secret.kind.name} ${_masked(secret.value)}',
        isPublic: secret.kind.isPublic,
      );
    }
  }

  /// The files git keeps or would add, then every version of every file in its history. Without git,
  /// the files of the folder.
  Future<void> project() async {
    final git = _git(const <String>['rev-parse', '--is-shallow-repository']);
    final files = git == null
        ? _filesWithoutGit()
        : _git(const <String>['ls-files', '-z', '--cached', '--others', '--exclude-standard'])!
              .split('\u0000');
    var count = 0;
    for (final path in files.toSet()) {
      final file = File('$root/$path');
      if (path.isEmpty || !file.existsSync()) continue;
      count++;
      _file(path, file.readAsBytesSync(), place: path, lines: true, found: _current);
    }
    out.writeln('Project: $count files');
    if (git == null) {
      out.writeln('Not a git repository: no history to check');
      return;
    }
    out.writeln('Git history: ${await _history()} versions of files');
    if (git.trim() == 'true') {
      out.writeln('A shallow clone: run `git fetch --unshallow` to check the whole history');
    }
  }

  String? _git(List<String> arguments) {
    try {
      final result = Process.runSync(
        'git',
        arguments,
        workingDirectory: root,
        stdoutEncoding: utf8,
      );
      return result.exitCode == 0 ? result.stdout as String : null;
    } on ProcessException {
      return null;
    }
  }

  List<String> _filesWithoutGit() {
    const skipped = <String>{'.git', '.dart_tool', 'build', 'Pods', 'coverage'};
    final files = <String>[];
    void walk(Directory folder) {
      for (final entity in folder.listSync(followLinks: false)) {
        final path = _relative(entity.path, root);
        if (entity is File) files.add(path);
        if (entity is Directory && !skipped.contains(path.split('/').last)) walk(entity);
      }
    }

    walk(Directory(root));
    return files;
  }

  /// Checks every blob that a branch or a tag reaches; returns how many there are.
  Future<int> _history() async {
    final paths = <String, String>{};
    for (final line in (_git(const <String>['rev-list', '--objects', '--all']) ?? '').split('\n')) {
      // `<hash> <path>`; a commit and the root folder have no path.
      final space = line.indexOf(' ');
      if (space > 0 && space + 1 < line.length) {
        paths[line.substring(0, space)] = line.substring(space + 1);
      }
    }
    if (paths.isEmpty) return 0;
    final process = await Process.start('git', const <String>[
      'cat-file',
      '--batch',
    ], workingDirectory: root);
    final errors = process.stderr.drain<void>();
    process.stdin.write(paths.keys.map((hash) => '$hash\n').join());
    unawaited(process.stdin.close());
    var count = 0;
    final seen = <String>{..._current};
    await for (final (:hash, :type, :bytes) in _objects(process.stdout)) {
      if (type != 'blob') continue;
      count++;
      final path = paths[hash]!;
      final found = <String>{};
      _file(path, bytes, place: 'git history: $path', seen: seen, found: found);
      seen.addAll(found);
    }
    await errors;
    return count;
  }

  /// Looks inside [path]: a `.apk`, `.aab` or `.ipa`, or a folder with a build.
  void build(String path) {
    final name = _relative(path, root);
    final stat = FileStat.statSync(path);
    var count = 0;
    void file(String inner, Uint8List bytes) {
      count++;
      _file(inner, bytes, place: '$name: $inner');
      _obfuscation(inner, bytes, place: '$name: $inner');
      if (!name.endsWith('.apk') && RegExp(r'^META-INF/[^/]+\.(RSA|DSA|EC)$').hasMatch(inner)) {
        _signature(name, bytes, place: '$name: $inner');
      }
      // Flutter's own flutter.js.map holds nothing of the app.
      if (RegExp(r'\.dart\..*\.map$').hasMatch(inner)) {
        _add(
          fingerprint('$name $inner'),
          '$name: $inner',
          'a source map: it gives back the names of files, classes and functions; keep it for the '
              'crash reporter, do not deploy it',
        );
      }
    }

    if (stat.type == FileSystemEntityType.directory) {
      for (final entity in Directory(path).listSync(recursive: true, followLinks: false)) {
        if (entity is File) file(_relative(entity.path, path), entity.readAsBytesSync());
      }
    } else {
      final bytes = File(path).readAsBytesSync();
      _unzip(bytes).forEach(file);
      // An .apk keeps its signature between the files and the list of them.
      if (name.endsWith('.apk')) _signature(name, bytes, place: name);
    }
    out.writeln('$name (built ${'${stat.modified}'.substring(0, 16)}): $count files');
  }

  /// Compiled Dart code names a few files in its error messages; without --obfuscate it names every
  /// library (measured on a new app: 4 with it, 324 without).
  void _obfuscation(String path, Uint8List bytes, {required String place}) {
    final isDartCode =
        path.endsWith('libapp.so') ||
        path.endsWith('data/app.so') ||
        RegExp(r'App\.framework/(Versions/\w+/)?App$').hasMatch(path);
    if (!isDartCode) return;
    final libraries = RegExp(r'package:\w+/[\w/.]+\.dart')
        .allMatches(latin1.decode(bytes))
        .map((match) => match[0])
        .toSet();
    if (libraries.length > 50) {
      _add(
        fingerprint('obfuscate $path'),
        place,
        'built without --obfuscate: it names ${libraries.length} Dart libraries',
      );
    }
  }

  /// The certificate of the debug key names its owner "Android Debug" (13 characters, the byte before
  /// the text). `flutter create` signs the release with it.
  void _signature(String build, Uint8List bytes, {required String place}) {
    if (!latin1.decode(bytes).contains('\u000dAndroid Debug')) return;
    _add(
      fingerprint('debug key $build'),
      place,
      'signed with the debug key: Google Play refuses it, and a build signed with your own key does '
      'not install over it',
    );
  }

  void missingBuild() => _isBuildMissing = true;

  int report() {
    final problems = _findings.where((finding) => !finding.isPublic).toList();
    final notes = _findings.where((finding) => finding.isPublic);
    out.writeln();
    for (final (:id, :place, :text, isPublic: _) in problems) {
      out.writeln('FIX   $place\n      $text  [$id]');
    }
    for (final (:id, :place, :text, isPublic: _) in notes) {
      out.writeln('NOTE  $place\n      $text  [$id]');
    }
    if (notes.isNotEmpty) {
      out.writeln(
        '\nNOTE: an app may hold a Google API key, but anyone can read it: restrict it to the app '
        'and to the APIs it needs in the Google Cloud Console.',
      );
    }
    if (problems.isNotEmpty) {
      out.writeln(
        '\n${problems.length} to fix. A key that was in git or in a build is known: revoke it '
        'first, then remove it.\nSettled ones go to $allowedFile: the code in [ ] and the reason.',
      );
    } else {
      out.writeln('No secrets found.');
    }
    if (_isBuildMissing) {
      out.writeln('No release build to look into: build first, or pass --no-build.');
    }
    return problems.isEmpty && !_isBuildMissing ? 0 : 1;
  }
}

/// The start of [value] and its length: enough to find it, not to use it.
String _masked(String value) => value.startsWith('-----')
    ? ''
    : '${value.substring(0, value.contains('://') ? value.indexOf('://') + 3 : 7)}... '
          '(${value.length} characters)';

/// Eight hex digits of [value] (FNV-1a): a name for it in [allowedFile] that does not give it away.
String fingerprint(String value) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(value)) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// The answers of `git cat-file --batch`: `<hash> <type> <size>`, a line break, the content and
/// another line break.
Stream<({String hash, String type, Uint8List bytes})> _objects(Stream<List<int>> output) async* {
  var buffer = Uint8List(0);
  var start = 0;
  final pending = <List<int>>[];
  var pendingLength = 0;
  var needed = 1;
  await for (final chunk in output) {
    pending.add(chunk);
    pendingLength += chunk.length;
    // A large file comes in many chunks: they are joined once there are enough.
    if (buffer.length - start + pendingLength < needed) continue;
    final joined = BytesBuilder(copy: false)..add(Uint8List.sublistView(buffer, start));
    pending.forEach(joined.add);
    buffer = joined.takeBytes();
    start = 0;
    pending.clear();
    pendingLength = 0;
    while (true) {
      final end = buffer.indexOf(10, start);
      if (end < 0) {
        needed = buffer.length - start + 1;
        break;
      }
      final header = latin1.decode(Uint8List.sublistView(buffer, start, end)).split(' ');
      final size = header.length == 3 ? int.parse(header[2]) : 0;
      final next = header.length == 3 ? end + 1 + size + 1 : end + 1;
      if (next > buffer.length) {
        needed = next - start;
        break;
      }
      if (header.length == 3) {
        yield (
          hash: header[0],
          type: header[1],
          bytes: Uint8List.sublistView(buffer, end + 1, end + 1 + size),
        );
      }
      start = next;
    }
  }
}

/// The files in the zip archive [bytes] (`.apk`, `.aab` and `.ipa` are ones), read by the list at
/// its end.
Map<String, Uint8List> _unzip(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);

  var end = bytes.length - 22;
  while (end >= 0 && u32(end) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('Not a zip archive');
  final files = <String, Uint8List>{};
  var at = u32(end + 16);
  for (var left = u16(end + 10); left > 0; left--) {
    final method = u16(at + 10);
    final size = u32(at + 20);
    final nameLength = u16(at + 28);
    final local = u32(at + 42);
    final name = utf8.decode(
      Uint8List.sublistView(bytes, at + 46, at + 46 + nameLength),
      allowMalformed: true,
    );
    final start = local + 30 + u16(local + 26) + u16(local + 28);
    final content = Uint8List.sublistView(bytes, start, start + size);
    if (!name.endsWith('/')) {
      files[name] = switch (method) {
        0 => content,
        8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(content)),
        _ => throw FormatException('Unknown compression $method of $name'),
      };
    }
    at += 46 + nameLength + u16(at + 30) + u16(at + 32);
  }
  return files;
}
