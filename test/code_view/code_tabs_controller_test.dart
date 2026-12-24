import 'dart:async';
import 'dart:io';

import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_history.dart';
import 'package:flutter_code_agent/code_view/controller/code_tabs_controller.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';

void main() {
  const root = '/work/app';
  const main = '$root/lib/main.dart';
  const pubspec = '$root/pubspec.yaml';
  late MemoryCodeFilesRepository files;
  late MemoryCodeViewStateRepository state;
  late StreamController<FileChange> changes;

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{main: 'a\nb\nc\nd\n', pubspec: 'name: app\n'},
    );
    state = MemoryCodeViewStateRepository();
    changes = StreamController<FileChange>.broadcast();
  });

  tearDown(() => changes.close());

  CodeTabsController create() {
    final tabs = CodeTabsController(
      projectId: 1,
      root: root,
      files: files,
      state: state,
      changes: changes.stream,
    );
    addTearDown(tabs.dispose);
    return tabs;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('open adds a tab and activates it', () async {
    final tabs = create();

    await tabs.open(main);
    await tabs.open(pubspec);

    expect(tabs.tabs.map((tab) => tab.path), <String>[main, pubspec]);
    expect(tabs.active?.path, pubspec);
  });

  test('open reuses the tab and moves the caret to the line', () async {
    final tabs = create();
    await tabs.open(main);
    await tabs.open(pubspec);

    final document = await tabs.open(main, line: 3);

    expect(tabs.tabs, hasLength(2));
    expect(tabs.active, same(document));
    expect(document.editing.selection, const CodeLineSelection.collapsed(index: 2, offset: 0));
  });

  test('a line past the end goes to the last line', () async {
    final tabs = create();

    final document = await tabs.open(main, line: 99);

    expect(document.editing.selection.extentIndex, document.editing.lineCount - 1);
  });

  test('close refuses a dirty tab unless discard', () async {
    final tabs = create();
    final document = await tabs.open(main);
    document.editing.replaceSelection('x');

    expect(tabs.close(main), isFalse);
    expect(tabs.tabs, hasLength(1));

    expect(tabs.close(main, discard: true), isTrue);
    expect(tabs.tabs, isEmpty);
    expect(tabs.active, isNull);
  });

  test('closing the active tab activates its neighbour', () async {
    final tabs = create();
    await tabs.open(main);
    await tabs.open(pubspec);
    tabs
      ..activate(main)
      ..close(main);

    expect(tabs.active?.path, pubspec);
  });

  test('an outside change reloads a clean tab and marks a dirty one', () async {
    final tabs = create();
    final clean = await tabs.open(main);
    final dirty = await tabs.open(pubspec);
    dirty.editing.replaceSelection('x');
    await settle();

    files
      ..put(main, 'agent\n', notify: false)
      ..put(pubspec, 'agent\n', notify: false);
    changes
      ..add(const FileChange(path: main, kind: FileChangeKind.modified))
      ..add(const FileChange(path: pubspec, kind: FileChangeKind.modified));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(clean.editing.text, 'agent\n');
    expect(dirty.changedOnDisk, isTrue);
  });

  test('a watch error keeps the tabs', () async {
    final tabs = create();
    await tabs.open(main);

    changes.addError(const FileSystemException('watch failed'));
    await settle();

    expect(tabs.tabs, hasLength(1));
  });

  test('deleting a folder marks the tabs under it deleted', () async {
    final tabs = create();
    final document = await tabs.open(main);
    files.remove('$root/lib', notify: false);

    changes.add(const FileChange(path: '$root/lib', kind: FileChangeKind.deleted));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(document.deleted, isTrue);
  });

  test('unsavedCount and saveAll', () async {
    final tabs = create();
    (await tabs.open(main)).editing.replaceSelection('x');
    (await tabs.open(pubspec)).editing.replaceSelection('y');

    expect(tabs.unsavedCount, 2);
    expect(await tabs.saveAll(), isTrue);
    expect(tabs.unsavedCount, 0);
    expect(files.files[main], 'xa\nb\nc\nd\n');
  });

  test('saveAll returns false on a conflict and keeps that one unsaved', () async {
    final tabs = create();
    (await tabs.open(main)).editing.replaceSelection('x');
    files.put(main, 'theirs\n', notify: false);

    expect(await tabs.saveAll(), isFalse);
    expect(tabs.unsavedCount, 1);
  });

  test('mode, tabs, active and width are saved and restored', () async {
    final tabs = create();
    await tabs.restore();
    await tabs.open(main);
    await tabs.open(pubspec);
    tabs
      ..activate(main)
      ..setMode(CodeViewMode.code)
      ..setExplorerWidth(300);
    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(
      state.states[1],
      const CodeViewState(
        mode: CodeViewMode.code,
        tabs: <String>['lib/main.dart', 'pubspec.yaml'],
        activeTab: 'lib/main.dart',
        explorerWidth: 300,
      ),
    );
    // One save for the burst of changes.
    expect(state.saves, hasLength(1));

    final again = create();
    await again.restore();

    expect(again.mode, CodeViewMode.code);
    expect(again.tabs.map((tab) => tab.path), <String>[main, pubspec]);
    expect(again.active?.path, main);
    expect(again.explorerWidth, 300);
  });

  test('a mode and width set before the saved state loads are kept', () async {
    state.states[1] = const CodeViewState(explorerWidth: 300);
    final tabs = create()
      ..setMode(CodeViewMode.code)
      ..setExplorerWidth(200);

    await tabs.restore();

    expect(tabs.mode, CodeViewMode.code);
    expect(tabs.explorerWidth, 200);
  });

  test('a missing file is dropped on restore', () async {
    state.states[1] = const CodeViewState(
      tabs: <String>['lib/gone.dart', 'pubspec.yaml'],
      activeTab: 'lib/gone.dart',
    );
    final tabs = create();

    await tabs.restore();

    expect(tabs.tabs.map((tab) => tab.path), <String>[pubspec]);
    expect(tabs.active?.path, pubspec);
  });

  test('the explorer width is clamped', () {
    final tabs = create()..setExplorerWidth(50);
    expect(tabs.explorerWidth, 180);

    tabs.setExplorerWidth(900);
    expect(tabs.explorerWidth, 480);
  });

  test('a pending state is saved on dispose', () async {
    CodeTabsController(
        projectId: 1,
        root: root,
        files: files,
        state: state,
        changes: changes.stream,
      )
      ..setMode(CodeViewMode.code)
      ..dispose();
    await settle();

    expect(state.states[1]?.mode, CodeViewMode.code);
  });

  test('a file outside the project opens read-only and is not restored', () async {
    const outside = '/outside/a.dart';
    files.put(outside, 'class A {}\n', notify: false);
    final tabs = create();
    await tabs.restore();
    final readOnly = await tabs.open(outside);
    final own = await tabs.open(main);

    expect(readOnly.readOnly, isTrue);
    expect(own.readOnly, isFalse);
    readOnly.editing.replaceSelection('x');
    expect(readOnly.dirty, isFalse);
    expect(tabs.unsavedCount, 0);
    await readOnly.save();
    expect(files.files[outside], 'class A {}\n');
    tabs.activate(outside);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(state.states[1]?.tabs, <String>['lib/main.dart']);
    expect(state.states[1]?.activeTab, isNull);

    final again = create();
    await again.restore();

    expect(again.tabs.map((tab) => tab.path), <String>[main]);
  });

  test('a read-only tab ignores changes on disk', () async {
    const outside = '/outside/a.dart';
    files.put(outside, 'class A {}\n', notify: false);
    final tabs = create();
    final document = await tabs.open(outside);

    files.put(outside, 'class B {}\n', notify: false);
    changes.add(const FileChange(path: outside, kind: FileChangeKind.modified));
    await settle();
    await settle();

    expect(document.editing.text, 'class A {}\n');
  });

  test('open with line and column unfolds and places the caret', () async {
    files.put(main, 'void a() {\n  1;\n  2;\n}\nvoid b() {}\n', notify: false);
    final tabs = create();
    final document = await tabs.open(main);
    document.editing.collapseChunk(0, 3);
    expect(document.editing.codeLines.length, lessThan(6));

    await tabs.open(main, line: 5, column: 5);

    expect(document.editing.selection, const CodeLineSelection.collapsed(index: 4, offset: 5));
    expect(document.editing.codeLines[4].text, 'void b() {}');
  });

  test('a document turning dirty notifies the tabs', () async {
    final tabs = create();
    final document = await tabs.open(main);
    var notified = 0;
    tabs.addListener(() => notified++);

    document.editing.replaceSelection('x');

    expect(notified, greaterThan(0));
  });

  group('openAll', () {
    CodePlace place(String path, [int line = 0, int character = 0]) =>
        (path: path, position: LspPosition(line: line, character: character));

    test('opens the files in order, at their places, and activates the first', () async {
      final tabs = create();
      await tabs.open(pubspec);

      final first = await tabs.openAll(<CodePlace>[place(main, 2, 1), place(pubspec, 0, 4)]);

      expect(first?.path, main);
      expect(tabs.active, same(first));
      expect(tabs.tabs.map((tab) => tab.path), <String>[pubspec, main]);
      expect(first?.editing.selection, const CodeLineSelection.collapsed(index: 2, offset: 1));
      expect(
        tabs.tabs.first.editing.selection,
        const CodeLineSelection.collapsed(index: 0, offset: 4),
      );
    });

    test('reads 20 files at the same time and notifies once', () async {
      final paths = <String>[for (var i = 0; i < 20; i++) '$root/lib/f$i.dart'];
      for (final path in paths) {
        files.put(path, 'x\n', notify: false);
      }
      final gate = Completer<void>();
      final read = <String>[];
      files.onRead = (path) {
        read.add(path);
        return gate.future;
      };
      final tabs = create();
      final active = <String?>[];
      tabs.addListener(() => active.add(tabs.active?.path));

      final opened = tabs.openAll(paths.map(place).toList());
      await settle();
      expect(read, paths);
      expect(active, isEmpty);
      gate.complete();
      await opened;

      expect(active, <String>[paths.first]);
      expect(tabs.tabs.map((tab) => tab.path), paths);
    });

    test('skips missing files; without any left nothing changes', () async {
      final tabs = create();

      final first = await tabs.openAll(<CodePlace>[place('$root/gone.dart'), place(main)]);
      expect(first?.path, main);
      expect(tabs.tabs, hasLength(1));

      var notified = 0;
      tabs.addListener(() => notified++);
      expect(await tabs.openAll(<CodePlace>[place('$root/gone.dart')]), isNull);
      expect(notified, 0);
      expect(tabs.active?.path, main);
    });

    test('a tab closed while the others are read stays closed', () async {
      final tabs = create();
      await tabs.open(main);
      final gate = Completer<void>();
      files.onRead = (_) => gate.future;

      final opened = tabs.openAll(<CodePlace>[place(main), place(pubspec)]);
      tabs.close(main);
      gate.complete();

      expect((await opened)?.path, pubspec);
      expect(tabs.tabs.map((tab) => tab.path), <String>[pubspec]);
    });

    group('while a slow file is read', () {
      const slow = '$root/lib/slow.dart';
      late Map<String, Completer<void>> held;

      setUp(() {
        files.put(slow, 'x\n', notify: false);
        held = <String, Completer<void>>{slow: Completer<void>()};
        files.onRead = (path) => held[path]?.future;
      });

      List<String> paths(CodeTabsController tabs) => <String>[
        for (final tab in tabs.tabs) tab.path,
      ];

      test('a file the user opens and edits has one tab, with the edits', () async {
        final tabs = create();
        final all = tabs.openAll(<CodePlace>[place(main, 2), place(slow)]);
        await settle();

        final mine = await tabs.open(main);
        mine.editing.replaceSelection('mine');
        held[slow]!.complete();
        final first = await all;

        expect(paths(tabs), <String>[main, slow]);
        expect(first, same(mine));
        expect(tabs.active, same(mine));
        expect(mine.dirty, isTrue);
        expect(mine.editing.text, 'minea\nb\nc\nd\n');
        expect(mine.editing.selection.extentIndex, 2);
      });

      test('a tab closed and opened again gets its caret and is shown first', () async {
        final tabs = create();
        await tabs.open(main);
        final all = tabs.openAll(<CodePlace>[place(main, 2), place(slow)]);
        await settle();

        tabs.close(main);
        final again = await tabs.open(main);
        held[slow]!.complete();

        expect(await all, same(again));
        expect(paths(tabs), <String>[main, slow]);
        expect(tabs.active, same(again));
        expect(again.editing.selection.extentIndex, 2);
      });

      test('an open whose read ends later uses the tab that is there by then', () async {
        final tabs = create();
        final all = tabs.openAll(<CodePlace>[place(main), place(slow)]);
        await settle();
        // The file is read again: the first read of it is over.
        held[main] = Completer<void>();
        final open = tabs.open(main, line: 3);
        await settle();
        held[slow]!.complete();
        final first = await all;

        held[main]!.complete();

        expect(await open, same(first));
        expect(paths(tabs), <String>[main, slow]);
        expect(first?.disposed, isFalse);
        expect(first?.editing.selection.extentIndex, 2);
      });

      for (final openFirst in const <bool>[true, false]) {
        for (final sharedLast in const <bool>[true, false]) {
          test('a read shared with an open asked ${openFirst ? 'before' : 'after'}, ending '
              '${sharedLast ? 'last' : 'first'}, gives one living tab', () async {
            held[main] = Completer<void>();
            final tabs = create();
            late final Future<CodeDocument> open;
            if (openFirst) open = tabs.open(main);
            final all = tabs.openAll(<CodePlace>[place(main, 2), place(slow)]);
            if (!openFirst) open = tabs.open(main);
            await settle();

            for (final path in sharedLast ? <String>[slow, main] : <String>[main, slow]) {
              held[path]!.complete();
              await settle();
            }

            final document = await open;
            expect(await all, same(document));
            expect(paths(tabs), <String>[main, slow]);
            expect(tabs.active, same(document));
            expect(document.disposed, isFalse);
            expect(document.editing.selection.extentIndex, 2);
          });
        }
      }
    });
  });

  test('a file opened while the saved tabs are restored has one tab', () async {
    state.states[1] = const CodeViewState(tabs: <String>['lib/main.dart']);
    final gate = Completer<void>();
    files.onRead = (_) => gate.future;
    final tabs = create();
    final restored = tabs.restore();
    await settle();

    final open = tabs.open(main);
    await settle();
    gate.complete();
    await restored;

    expect(tabs.tabs, <Object>[same(await open)]);
  });
}
