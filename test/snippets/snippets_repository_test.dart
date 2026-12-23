import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late io.Directory root;
  late String folder;
  late io.File file;
  late _Bundle bundle;
  late List<String> commands;
  late SnippetsRepositoryImpl snippets;

  /// The exit codes of the next commands; 0 when there are no more.
  late List<int> exitCodes;

  setUp(() {
    root = io.Directory.systemTemp.createTempSync('snippets_');
    // Watch events name the resolved path (`/private/var/…` on macOS).
    root = io.Directory(root.resolveSymbolicLinksSync());
    folder = p.join(root.path, 'snippets');
    file = io.File(p.join(folder, 'dart.json'));
    bundle = _Bundle('{"Stack": {"prefix": "stack", "body": "Stack()"}}');
    commands = <String>[];
    exitCodes = <int>[];
    snippets = SnippetsRepositoryImpl(
      bundle: bundle,
      folder: folder,
      runProcess: (executable, arguments) async {
        commands.add(<String>[executable, ...arguments].join(' '));
        return io.ProcessResult(0, exitCodes.isEmpty ? 0 : exitCodes.removeAt(0), '', 'no app');
      },
    );
  });

  tearDown(() async {
    await snippets.dispose();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  /// A file with a snippet for each of [names].
  String json(List<String> names) => jsonEncode(<String, Object?>{
    for (final name in names) name: <String, Object?>{'prefix': name, 'body': '$name()'},
  });

  void write(List<String> names) =>
      (file..createSync(recursive: true)).writeAsStringSync(json(names));

  List<String> userNames() => <String>[
    for (final template in snippets.library.value.user) ...template.prefixes,
  ];

  /// Waits until the state of the user's file is [state].
  Future<void> reaches(UserSnippets state) async {
    final reached = Completer<void>();
    void check() {
      if (snippets.library.value.file == state && !reached.isCompleted) reached.complete();
    }

    snippets.library.addListener(check);
    check();
    try {
      await reached.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => fail('still ${snippets.library.value.file}, not $state'),
      );
    } finally {
      snippets.library.removeListener(check);
    }
  }

  /// FSEvents needs a moment before it reports.
  Future<void> watching() => Future<void>.delayed(const Duration(milliseconds: 300));

  group('load', () {
    test('reads nothing before it is called, and once however often it is', () async {
      write(<String>['mine']);
      expect(bundle.loads, 0);
      expect(snippets.library.value.builtin, isEmpty);
      expect(snippets.library.value.user, isEmpty);

      await Future.wait(<Future<void>>[snippets.load(), snippets.load()]);
      await snippets.load();

      expect(bundle.loads, 1);
      expect(snippets.library.value.builtin.single.prefixes, <String>['stack']);
      expect(userNames(), <String>['mine']);
      expect(snippets.library.value.file, const UserSnippets$Loaded(1));
    });

    test('without a file is Missing and creates nothing', () async {
      await snippets.load();

      expect(snippets.library.value.file, const UserSnippets$Missing());
      expect(snippets.library.value.builtin, hasLength(1));
      expect(io.Directory(folder).existsSync(), isFalse);
    });

    test('names the line of a broken file', () async {
      (file..createSync(recursive: true)).writeAsStringSync('{\n"a": {}\n"b": {}\n}');

      await snippets.load();

      expect(
        snippets.library.value.file,
        const UserSnippets$Broken(2, SnippetFileProblem.missingComma),
      );
      expect(snippets.library.value.builtin, hasLength(1));
    });

    test('a file that is not UTF-8 is broken', () async {
      (file..createSync(recursive: true)).writeAsBytesSync(<int>[0x7B, 0xE9, 0x7D]);

      await snippets.load();

      expect(snippets.library.value.file, const UserSnippets$Broken(1, SnippetFileProblem.syntax));
      expect(snippets.library.value.builtin, hasLength(1));
    });

    test('a file nobody may read is Unreadable; the snippets already loaded stay', () async {
      void mode(String mode) => io.Process.runSync('chmod', <String>[mode, file.path]);
      write(<String>['mine']);
      mode('000');

      await snippets.load();
      expect(snippets.library.value.file, const UserSnippets$Unreadable());
      expect(snippets.library.value.builtin, hasLength(1));

      mode('600');
      await snippets.openUserFile();
      expect(snippets.library.value.file, const UserSnippets$Loaded(1));

      mode('000');
      await snippets.openUserFile();
      expect(snippets.library.value.file, const UserSnippets$Unreadable());
      expect(userNames(), <String>['mine']);
    });

    test("a built-in set that cannot be read leaves the user's", () async {
      final logged = <String>[];
      final console = ErrorUtil.console;
      ErrorUtil.console = logged.add;
      addTearDown(() => ErrorUtil.console = console);
      bundle.text = null;
      write(<String>['mine']);

      await snippets.load();
      await ErrorUtil.settled();

      expect(snippets.library.value.builtin, isEmpty);
      expect(userNames(), <String>['mine']);
      expect(logged, isNotEmpty);
    });

    test('a folder that cannot be watched is still read', () async {
      write(<String>['mine']);

      await io.IOOverrides.runZoned(
        snippets.load,
        fsWatch: (path, events, recursive) =>
            Stream<io.FileSystemEvent>.error(const io.FileSystemException('no watch')),
      );
      await pumpEventQueue();

      expect(snippets.library.value.builtin, hasLength(1));
      expect(userNames(), <String>['mine']);
    });

    test('in a folder nobody may search leaves the built-in set, until that is repaired', () async {
      void mode(String mode) => io.Process.runSync('chmod', <String>[mode, root.path]);
      write(<String>['mine']);
      mode('000');
      addTearDown(() => mode('700'));

      await snippets.load();

      expect(snippets.library.value.builtin, hasLength(1));
      expect(snippets.library.value.file, const UserSnippets$Unreadable());

      mode('700');
      await snippets.openUserFile();
      expect(userNames(), <String>['mine']);
      await watching();

      write(<String>['mine', 'two']);
      await reaches(const UserSnippets$Loaded(2));
    });

    test('a watch that failed is tried again by openUserFile only', () async {
      final events = StreamController<io.FileSystemEvent>();
      addTearDown(events.close);
      var watches = 0;
      write(<String>['one']);

      await io.IOOverrides.runZoned(
        () async {
          await snippets.load();
          await Future<void>.delayed(SnippetsRepositoryImpl.settleDelay * 2);
          expect(watches, 1);

          await snippets.openUserFile();
          expect(watches, 2);
        },
        fsWatch: (_, _, _) => ++watches == 1
            ? Stream<io.FileSystemEvent>.error(const io.FileSystemException('no watch'))
            : events.stream,
      );

      expect(events.hasListener, isTrue);
      write(<String>['one', 'two']);
      events.add(io.FileSystemModifyEvent(file.path, false, true));
      await reaches(const UserSnippets$Loaded(2));
    });

    test('reads the set of the app', () async {
      final own = SnippetsRepositoryImpl(bundle: rootBundle, folder: folder);
      addTearDown(own.dispose);

      await own.load();

      final index = own.library.value.index(builtin: true);
      for (final name in <String>['scaffold', 'col', 'initS']) {
        expect(index.matchesBefore(name)?.matches.first.prefix, name);
      }
    });
  });

  group('openUserFile', () {
    test('creates the file with an example in comments and opens it', () async {
      await snippets.openUserFile();

      final text = file.readAsStringSync();
      expect(readSnippetFile(text), isEmpty);
      expect(snippets.library.value.file, const UserSnippets$Loaded(0));
      expect(commands, <String>['open ${file.path}']);

      // The example works once its slashes are gone.
      final lines = const LineSplitter().convert(text);
      final example = lines.indexWhere((line) => line.contains('": {'));
      final uncommented = <String>[
        ...lines.take(example),
        for (final line in lines.skip(example)) line.replaceFirst('// ', ''),
      ];
      final snippet = readSnippetFile(uncommented.join('\n')).single;
      expect(snippet.prefixes, isNotEmpty);
      expect(snippet.body, allOf(contains(r'$1'), contains(r'$0')));
      expect(snippet.description, isNotEmpty);
    });

    test('opens it as a text when no app takes it', () async {
      exitCodes = <int>[1];

      await snippets.openUserFile();

      expect(commands, <String>['open ${file.path}', 'open -t ${file.path}']);
    });

    test('throws when neither works', () async {
      exitCodes = <int>[1, 1];

      await expectLater(snippets.openUserFile(), throwsA(isA<io.ProcessException>()));
    });

    test('never overwrites a file', () async {
      write(<String>['mine']);

      await snippets.openUserFile();
      await snippets.openUserFile();

      expect(file.readAsStringSync(), json(<String>['mine']));
      expect(userNames(), <String>['mine']);
      expect(commands, hasLength(2));
    });
  });

  group('the file on disk:', () {
    test('saved, replaced, broken, repaired and deleted', () async {
      write(<String>['one']);
      await snippets.load();
      await watching();

      write(<String>['one', 'two']);
      await reaches(const UserSnippets$Loaded(2));
      expect(userNames(), <String>['one', 'two']);

      io.File(p.join(folder, 'dart.json.tmp'))
        ..writeAsStringSync(json(<String>['one', 'two', 'three']))
        ..renameSync(file.path);
      await reaches(const UserSnippets$Loaded(3));

      file.writeAsStringSync('{\n"a": {');
      await reaches(const UserSnippets$Broken(2, SnippetFileProblem.unexpectedEnd));
      expect(userNames(), <String>['one', 'two', 'three']);
      expect(snippets.library.value.index(builtin: true).matchesBefore('thr'), isNotNull);

      write(<String>['four']);
      await reaches(const UserSnippets$Loaded(1));
      expect(userNames(), <String>['four']);

      file.deleteSync();
      await reaches(const UserSnippets$Missing());
      expect(userNames(), isEmpty);
      expect(snippets.library.value.builtin, hasLength(1));
    });

    test('a burst of changes is read once', () async {
      final events = StreamController<io.FileSystemEvent>();
      addTearDown(events.close);
      write(<String>['one']);
      await io.IOOverrides.runZoned(snippets.load, fsWatch: (_, _, _) => events.stream);
      var changes = 0;
      snippets.library.addListener(() => changes++);

      write(<String>['one', 'two']);
      for (var i = 0; i < 5; i++) {
        events.add(io.FileSystemModifyEvent(file.path, false, true));
      }
      await reaches(const UserSnippets$Loaded(2));
      await Future<void>.delayed(SnippetsRepositoryImpl.settleDelay * 2);

      expect(changes, 1);
    });

    test('a read that finds nothing new changes nothing', () async {
      final events = StreamController<io.FileSystemEvent>();
      addTearDown(events.close);
      write(<String>['one']);
      await io.IOOverrides.runZoned(snippets.load, fsWatch: (_, _, _) => events.stream);

      Future<void> readAgain() async {
        events.add(io.FileSystemModifyEvent(p.join(folder, '.DS_Store'), false, true));
        await Future<void>.delayed(SnippetsRepositoryImpl.settleDelay * 3);
      }

      final loaded = snippets.library.value;
      await readAgain();
      expect(snippets.library.value, same(loaded));

      file.writeAsStringSync('{]');
      await readAgain();
      final broken = snippets.library.value;
      expect(broken.file, const UserSnippets$Broken(1, SnippetFileProblem.syntax));
      await readAgain();
      expect(snippets.library.value, same(broken));

      // The text of the last good read again: the state is new.
      write(<String>['one']);
      await readAgain();
      expect(snippets.library.value.file, const UserSnippets$Loaded(1));

      // As many snippets, but others.
      write(<String>['two']);
      await readAgain();
      expect(userNames(), <String>['two']);

      file.deleteSync();
      await readAgain();
      final missing = snippets.library.value;
      expect(missing.file, const UserSnippets$Missing());
      await readAgain();
      expect(snippets.library.value, same(missing));
    });

    test('its folder deleted, then created again by openUserFile', () async {
      write(<String>['one']);
      await snippets.load();
      await watching();

      io.Directory(folder).deleteSync(recursive: true);
      await reaches(const UserSnippets$Missing());

      await snippets.openUserFile();
      expect(snippets.library.value.file, const UserSnippets$Loaded(0));
      await watching();

      write(<String>['one', 'two']);
      await reaches(const UserSnippets$Loaded(2));
    });

    test('its folder replaced at once', () async {
      write(<String>['one']);
      await snippets.load();
      await watching();

      io.Directory(folder).deleteSync(recursive: true);
      write(<String>['one', 'two']);
      await reaches(const UserSnippets$Loaded(2));
      await watching();

      write(<String>['one', 'two', 'three']);
      await reaches(const UserSnippets$Loaded(3));
    });
  });

  group('dispose changes nothing and throws nothing', () {
    test('while the built-in set is read', () async {
      write(<String>['one']);
      final before = snippets.library.value;

      final loading = snippets.load();
      await snippets.dispose();
      await loading;

      expect(snippets.library.value, same(before));
    });

    test("while the user's file is read", () async {
      write(<String>['one']);
      final before = snippets.library.value;
      // The watch starts right before the read.
      final reading = Completer<void>();

      final loading = io.IOOverrides.runZoned(
        snippets.load,
        fsWatch: (_, _, _) {
          reading.complete();
          return const Stream<io.FileSystemEvent>.empty();
        },
      );
      await reading.future;
      await snippets.dispose();
      expect(snippets.library.value, same(before));
      await loading;

      expect(snippets.library.value, same(before));
    });
  });

  test('after dispose no change arrives and no watcher runs', () async {
    final events = StreamController<io.FileSystemEvent>();
    addTearDown(events.close);
    write(<String>['one']);
    await io.IOOverrides.runZoned(
      snippets.load,
      fsWatch: (path, _, _) => path == folder ? events.stream : const Stream.empty(),
    );
    expect(events.hasListener, isTrue);
    var changes = 0;
    snippets.library.addListener(() => changes++);

    write(<String>['one', 'two']);
    events.add(io.FileSystemModifyEvent(file.path, false, true));
    await pumpEventQueue();
    await snippets.dispose();

    expect(events.hasListener, isFalse);
    await Future<void>.delayed(SnippetsRepositoryImpl.settleDelay * 3);
    expect(changes, 0);
    expect(snippets.library.value.file, const UserSnippets$Loaded(1));
  });
}

/// Gives [text] for the built-in set and counts how often it was asked; `null` fails.
final class _Bundle extends CachingAssetBundle {
  _Bundle(this.text);

  String? text;
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    if (key != SnippetsRepositoryImpl.builtinAsset) throw FlutterError('No asset $key');
    loads++;
    final text = this.text;
    if (text == null) throw FlutterError('No asset $key');
    return ByteData.sublistView(utf8.encode(text));
  }
}
