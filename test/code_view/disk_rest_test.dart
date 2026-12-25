import 'dart:async';
import 'dart:io' as io;

import 'package:clock/clock.dart' as clock;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  const root = '/p';
  const file = '$root/lib/a.dart';

  /// Runs [body] with a clock of its own, and [rested] to see what a wait that began when it is
  /// called has come to: `null` while it lasts.
  void withClock(
    void Function(FakeAsync async, DiskRest disk, bool? Function() Function() rested) body,
  ) => fakeAsync((async) {
    final disk = DiskRest();
    body(async, disk, () {
      bool? result;
      disk.rested().then((left) => result = left != null).ignore();
      return () {
        async.flushMicrotasks();
        return result;
      };
    });
  });

  group('the disk rests', () {
    test('from the start, without a timer', () {
      withClock((async, disk, rested) {
        expect(rested()(), isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('one second after the last change, not before', () {
      withClock((async, disk, rested) {
        disk.changed(file);
        final first = rested();
        async.elapse(const Duration(milliseconds: 600));
        disk.changed(file);
        async.elapse(const Duration(milliseconds: 999));
        expect(first(), isNull);
        async.elapse(const Duration(milliseconds: 1));
        expect(first(), isTrue);
        expect(rested()(), isTrue);
      });
    });

    test('only for the rest of the second when the change was before', () {
      withClock((async, disk, rested) {
        disk.changed(file);
        async.elapse(const Duration(milliseconds: 700));
        final late = rested();
        async.elapse(const Duration(milliseconds: 300));
        expect(late(), isTrue);
      });
    });

    test('when the clock of the computer was set back', () async {
      var now = DateTime(2026, 5, 2);
      await clock.withClock(clock.Clock(() => now), () async {
        final disk = DiskRest()..changed(file);
        now = DateTime(2026, 5);
        expect(await disk.rested().timeout(const Duration(milliseconds: 100)), isNotNull);
      });
    });

    test('and what is left of the patience is for the next wait', () {
      withClock((async, disk, _) {
        disk.changed(file);
        Duration? left;
        disk.rested().then((value) => left = value).ignore();
        async.elapse(DiskRest.rest);
        expect(left, const Duration(seconds: 9));

        // Nothing to wait for takes nothing, and needs nothing.
        disk.rested(left!).then((value) => left = value).ignore();
        async.flushMicrotasks();
        expect(left, const Duration(seconds: 9));
        disk.rested(Duration.zero).then((value) => left = value).ignore();
        async.flushMicrotasks();
        expect(left, Duration.zero);

        disk
          ..changed(file)
          ..rested(const Duration(milliseconds: 400)).then((value) => left = value).ignore();
        async.elapse(const Duration(milliseconds: 399));
        expect(left, Duration.zero);
        async.elapse(const Duration(milliseconds: 1));
        expect(left, isNull);
      });
    });

    test('not within ten seconds of changes', () {
      withClock((async, disk, rested) {
        disk.changed(file);
        final wait = rested();
        for (var i = 0; i < 19; i++) {
          async.elapse(const Duration(milliseconds: 500));
          disk.changed(file);
        }
        expect(wait(), isNull);
        async.elapse(const Duration(milliseconds: 500));
        expect(wait(), isFalse);
      });
    });
  });

  test('Dart files count, and folders that came or went', () {
    final disk = DiskRest();
    int added(void Function() change) {
      final before = disk.changes;
      change();
      return disk.changes - before;
    }

    expect(added(() => disk.changed(file)), 1);
    expect(added(() => disk.changed('$root/README.md')), 0);
    expect(added(() => disk.changed('$root/pubspec.yaml')), 0);
    expect(added(() => disk.changed('$root/Podfile')), 0);
    expect(added(() => disk.changed('$root/.DS_Store')), 0);
    expect(added(() => disk.changed('$root/lib/moved', isDirectory: true)), 1);
    expect(added(() => disk.changed('$root/lib/v1.2', isDirectory: true)), 1);
    // Gone, so nobody knows what it was.
    expect(added(() => disk.changed('$root/lib/moved', isDirectory: null)), 1);
    expect(added(() => disk.changed('$root/README.md', isDirectory: null)), 0);
  });

  group('the files', () {
    late DiskRest disk;
    late MemoryCodeFilesRepository files;
    late DiskRestFiles noted;

    setUp(() {
      disk = DiskRest();
      files = MemoryCodeFilesRepository(files: <String, String>{file: 'a'});
      noted = DiskRestFiles(files, disk);
    });

    test("tell of the app's own writes and new names at once", () async {
      final stamp = await noted.write(file, 'b', expected: files.stamps[file]);
      expect((files.files[file], stamp, disk.changes), ('b', files.stamps[file], 1));

      await noted.rename(file, '$root/lib/b.dart');
      expect(files.files.keys, <String>['$root/lib/b.dart']);
      expect(disk.changes, greaterThan(1));
    });

    test('tell of what the watch reports, and pass it on', () async {
      final reported = <FileChange>[];
      final subscription = noted.watch(root).listen(reported.add);
      addTearDown(subscription.cancel);
      files.put(file, 'by an agent');
      await pumpEventQueue();
      expect((reported.single.path, disk.changes), (file, 1));
    });

    test(
      'tell of a file that was replaced and of one without an extension what they are',
      () async {
        final subscription = noted.watch(root).listen((_) {});
        addTearDown(subscription.cancel);
        files.put('$root/Podfile', 'x');
        await pumpEventQueue();
        expect(disk.changes, 0);
        files.putFolder('$root/lib/new');
        await pumpEventQueue();
        expect(disk.changes, 1);
      },
    );

    test('tell of writes that come too close for the watch to report any', () async {
      final folder = io.Directory(
        io.Directory.systemTemp.createTempSync('disk_rest_').resolveSymbolicLinksSync(),
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      final real = DiskRestFiles(
        CodeFilesRepositoryImpl(environment: const ShellEnvironment(<String, String>{})),
        disk,
      );
      final reported = <String>{};
      final subscription = real
          .watch(folder.path)
          .listen((change) => reported.add(p.basename(change.path)));
      addTearDown(subscription.cancel);
      // FSEvents needs a moment before it reports.
      await Future<void>.delayed(const Duration(milliseconds: 300));

      const writes = 25;
      for (var i = 0; i < writes; i++) {
        io.File(p.join(folder.path, 'f$i.dart')).writeAsStringSync('$i');
        await Future<void>.delayed(CodeFilesRepositoryImpl.mergeWindow * 0.6);
      }
      expect(disk.changes, greaterThan(1));
      final waited = Stopwatch()..start();
      expect(await disk.rested(), isNotNull);
      // Not a whole second: the last write is some time ago.
      expect(waited.elapsed, greaterThan(DiskRest.rest * 0.5));
      expect(reported, hasLength(writes));
    });

    test('tell nothing of a refused write', () async {
      final old = files.stamps[file];
      files.put(file, 'by an agent', notify: false);
      await expectLater(
        noted.write(file, 'b', expected: old),
        throwsA(isA<FileChangedOnDiskException>()),
      );
      expect(disk.changes, 0);
    });

    test('are read as they are', () async {
      expect((await noted.read(file)).text, 'a');
      expect(await noted.stamp(file), files.stamps[file]);
      expect((await noted.list(root, '$root/lib')).single.path, file);
      expect(await noted.realPath(file), file);
      expect(disk.changes, 0);
    });
  });

  test('a rename in a project looks at the file that declares the name', () async {
    const wid = '$root/lib/wid.dart';
    final analysis = MemoryDartAnalysisRepository();
    final workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: MemoryCodeFilesRepository(
        files: <String, String>{file: 'a', wid: 'class W { W({super.key}); }'},
      ),
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
    );
    addTearDown(workspace.close);
    LspRange range(int start) => LspRange(
      start: LspPosition(line: 0, character: start),
      end: LspPosition(line: 0, character: start + 1),
    );
    analysis
      ..onPrepareRename = ((path, text, position) =>
          (target: (range: range(0), name: 'a'), message: null))
      ..onDefinition = (path, text, position) => <LspLocation>[
        LspLocation(path: wid, range: range('class W { W({super.'.length)),
      ];
    await workspace.tabs.open(file);
    final rename = workspace.analysis!.renameFor(workspace.tabs.active!);
    addTearDown(rename.dispose);
    expect((await rename.show()).notice, CodeRenameNotice.nothing);
  });

  group('a rename in a project waits', () {
    const other = '$root/lib/other.dart';

    /// Runs [before] in a project and expects F2 to ask the server only once the disk rests.
    void waitsAfter(
      Future<void> Function(CodeWorkspace workspace, MemoryCodeFilesRepository files) before, {
      bool waits = true,
    }) => fakeAsync((async) {
      final files = MemoryCodeFilesRepository(files: <String, String>{file: 'a', other: 'b'});
      const name = LspRange(
        start: LspPosition(line: 0, character: 0),
        end: LspPosition(line: 0, character: 1),
      );
      var asked = 0;
      final analysis = MemoryDartAnalysisRepository()
        ..onPrepareRename = ((path, text, position) =>
            (target: (range: name, name: 'a'), message: null))
        ..onRename = (path, text, position, newName) {
          asked++;
          return (edit: null, message: 'No.');
        };
      final workspace = CodeWorkspace(
        projectId: 1,
        root: root,
        files: files,
        state: MemoryCodeViewStateRepository(),
        analysis: analysis,
      );
      unawaited(workspace.tabs.open(file));
      async.elapse(const Duration(seconds: 5));
      before(workspace, files).ignore();
      async.flushMicrotasks();

      final rename = workspace.analysis!.renameFor(workspace.tabs.active!);
      rename.show().ignore();
      async.flushMicrotasks();
      rename.submit('x').ignore();
      async.elapse(const Duration(milliseconds: 900));
      expect(asked, waits ? 0 : 1);
      async.elapse(const Duration(milliseconds: 100));
      expect(asked, 1);

      rename.dispose();
      workspace.dispose();
      async.flushMicrotasks();
    });

    test('not when nothing changed', () => waitsAfter((_, _) async {}, waits: false));

    test('after a save', () {
      waitsAfter((workspace, _) async {
        final document = workspace.tabs.active!;
        document.editing.replaceSelection('x');
        await workspace.tabs.save(document);
      });
    });

    test('after a change of several files', () {
      waitsAfter((workspace, _) async {
        await workspace.changes.apply(
          const ProjectChange(<FileChangeStep>[
            (from: file, to: file, before: 'a', after: 'c'),
            (from: other, to: other, before: 'b', after: 'c'),
          ]),
        );
      });
    });

    test('after somebody else wrote a file', () {
      waitsAfter((_, files) async => files.put(other, 'by an agent'));
    });
  });
}
