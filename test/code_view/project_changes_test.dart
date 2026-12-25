import 'dart:async';
import 'dart:io' as io;
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_tabs_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/controller/file_tree_controller.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';

void main() {
  const root = '/p';
  const closed = '$root/lib/closed.dart';
  const clean = '$root/lib/clean.dart';
  const dirty = '$root/lib/dirty.dart';
  const box = '$root/lib/box.dart';
  const crate = '$root/lib/crate.dart';
  late MemoryCodeFilesRepository files;
  late CodeTabsController tabs;
  late ProjectChanges changes;
  var viewClosed = false;

  void closeView() {
    viewClosed = true;
    changes.dispose();
    tabs.dispose();
  }

  /// Makes [changes] and [tabs] for [onDisk], instead of those there may be.
  void create(Map<String, String> onDisk, {bool again = true}) {
    if (again) closeView();
    files = MemoryCodeFilesRepository(files: onDisk);
    tabs = CodeTabsController(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
      changes: files.watch(root),
    );
    changes = ProjectChanges(files: files, tabs: tabs, root: root);
    viewClosed = false;
  }

  tearDown(() {
    if (!viewClosed) closeView();
  });

  setUp(
    () => create(<String, String>{
      closed: 'Box a;\nBox b;\n',
      clean: 'Box c;\nclean\n',
      dirty: 'Box d;\ndirty\n',
      box: 'class Box {}\nend\n',
    }, again: false),
  );

  /// Lets the watch report what was written, and the tabs look at it.
  Future<void> settle() => pumpEventQueue();

  CodeDocument? tab(String path) => tabs.tabs.where((tab) => tab.path == path).firstOrNull;

  /// Types [text] at the end of [document], letter by letter, as the keyboard does.
  void type(CodeDocument document, String text) {
    final editing = document.editing
      ..selection = CodeLineSelection.collapsed(
        index: document.editing.codeLines.length - 1,
        offset: document.editing.codeLines.last.length,
      );
    for (final letter in text.split('')) {
      final line = editing.extentLine.text + letter;
      editing.edit(
        TextEditingValue(
          text: line,
          selection: TextSelection.collapsed(offset: line.length),
        ),
      );
    }
  }

  /// The change that writes [to] for [from] in [paths], `null` for the files of the set-up; with
  /// [rename] the files get these names.
  Future<ProjectChange> replacing(
    String from,
    String to, {
    List<String> paths = const <String>[closed, clean, dirty],
    Map<String, String> rename = const <String, String>{},
  }) async => ProjectChange(<FileChangeStep>[
    for (final path in paths)
      await () async {
        final before = await changes.textOf(path);
        return (
          from: path,
          to: rename[path] ?? path,
          before: before,
          after: before.replaceAll(from, to),
        );
      }(),
  ]);

  /// Everything that a refused change must leave as it was: the disk and the tabs.
  Object snapshot() => (
    files: Map<String, String>.of(files.files).toString(),
    active: tabs.active?.path,
    tabs: <Object>[
      for (final CodeDocument(:path, :editing, :dirty, :changedOnDisk, :deleted, :error)
          in tabs.tabs)
        (path, editing.text, dirty, changedOnDisk, deleted, error),
    ].toString(),
  );

  /// The tabs show nothing about the disk: what was written is the app's own.
  void expectQuiet() {
    for (final document in tabs.tabs) {
      expect(document.changedOnDisk, isFalse, reason: document.path);
      expect(document.deleted, isFalse, reason: document.path);
      expect(document.error, isNull, reason: document.path);
    }
  }

  /// Opens [clean] and [dirty], the latter with unsaved edits at its end.
  Future<void> open() async {
    await tabs.open(clean);
    type(await tabs.open(dirty), 'mine');
  }

  group('textOf', () {
    test('is the text of the tab, else that of the disk', () async {
      await open();

      expect(await changes.textOf(closed), 'Box a;\nBox b;\n');
      expect(await changes.textOf(dirty), 'Box d;\ndirty\nmine');
    });

    test('an open file has the line break it is saved with, folded lines included', () async {
      create(<String, String>{clean: 'a {\r\nb\r\nc\r\n}\nd'});
      final document = await tabs.open(clean);
      document.editing.collapseChunk(0, 3);

      expect(await changes.textOf(clean), 'a {\r\nb\r\nc\r\n}\r\nd');
    });

    test('a file that is gone throws', () async {
      await expectLater(
        changes.textOf('$root/none.dart'),
        throwsA(isA<io.PathNotFoundException>()),
      );
    });
  });

  group('apply', () {
    test('changes closed, clean and unsaved files', () async {
      await open();

      final result = await changes.apply(await replacing('Box', 'Crate'));
      await settle();

      expect(result.refusal, isNull);
      expect(result.unsaved, 1);
      expect(files.files[closed], 'Crate a;\nCrate b;\n');
      expect(files.files[clean], 'Crate c;\nclean\n');
      expect(files.files[dirty], 'Box d;\ndirty\n');
      expect(tab(clean)!.editing.text, 'Crate c;\nclean\n');
      expect(tab(dirty)!.editing.text, 'Crate d;\ndirty\nmine');
      expect(tab(clean)!.dirty, isFalse);
      expect(tab(dirty)!.dirty, isTrue);
      expect(tab(clean)!.stamp, files.stamps[clean]);
      expect(tab(dirty)!.stamp, files.stamps[dirty]);
      expect(tab(closed), isNull);
      expectQuiet();
    });

    test('an open file is saved without `beforeSave` and can be saved again after it', () async {
      final document = await tabs.open(clean);
      var formatted = 0;
      tabs.beforeSave = (_) async => formatted++;

      await changes.apply(await replacing('Box', 'Crate'));
      expect(formatted, 0);

      type(document, 'x');
      await tabs.save(document);
      expect(files.files[clean], 'Crate c;\nclean\nx');
      expect(document.dirty, isFalse);
    });

    test('a closed file keeps each of its line breaks', () async {
      create(<String, String>{closed: 'Box\r\nBox\nBox\rBox'});

      await changes.apply(await replacing('Box', 'Crate', paths: <String>[closed]));

      expect(files.files[closed], 'Crate\r\nCrate\nCrate\rCrate');
    });

    test('an open file is saved with the break it mostly uses', () async {
      create(<String, String>{clean: 'Box\r\nBox\r\nBox\nend'});
      final document = await tabs.open(clean);

      final result = await changes.apply(await replacing('Box', 'Crate', paths: <String>[clean]));

      expect(result.refusal, isNull);
      expect(files.files[clean], 'Crate\r\nCrate\r\nCrate\r\nend');
      expect(document.dirty, isFalse);
    });

    test('the caret stays on the same code, and the change is one undo step', () async {
      final document = await tabs.open(clean, line: 1, column: 5);
      type(document, 'x');
      await tabs.save(document);
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 5);

      await changes.apply(await replacing('Box', 'Crate'));

      expect(document.editing.selection.extent.index, 0);
      expect(document.editing.selection.extent.offset, 7);
      document.editing.undo();
      expect(document.editing.text, 'Box c;\nclean\nx');
      document.editing.undo();
      expect(document.editing.text, 'Box c;\nclean\n');
    });

    test('a folded block is no unsaved edit: the file is written', () async {
      final text = <String>['Box {', for (var i = 0; i < 600; i++) ' $i', '}', 'end'].join('\n');
      create(<String, String>{closed: 'Box', clean: text});
      final document = await tabs.open(clean);
      document.editing.collapseChunk(0, 601);

      final result = await changes.apply(
        await replacing('Box', 'Crate', paths: <String>[closed, clean]),
      );

      expect(result, (refusal: null, unsaved: 0));
      expect(files.files[clean], text.replaceAll('Box', 'Crate'));
      expect(document.dirty, isFalse);
    });

    test('a change without files does nothing', () async {
      expect(await changes.apply(const ProjectChange(<FileChangeStep>[])), (
        refusal: null,
        unsaved: 0,
      ));
      expect(files.writes, isEmpty);
    });

    test('a file whose text stays is not written', () async {
      await changes.apply(await replacing('b;', 'c;', paths: <String>[closed, box]));

      expect(files.writes.map((write) => write.$1), <String>[closed]);
    });

    test('a second call meanwhile is refused as busy', () async {
      final change = await replacing('Box', 'Crate');

      final first = changes.apply(change);
      expect(changes.busy, isTrue);
      final second = await changes.apply(change);

      expect((second.refusal! as FilesChanged).paths, isEmpty);
      expect((await first).refusal, isNull);
      expect(changes.busy, isFalse);
      expect(files.writes, hasLength(3));
    });
  });

  group('nothing is written when', () {
    late ProjectChange change;

    setUp(() async {
      await open();
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[closed, clean, dirty, box],
        rename: <String, String>{box: crate},
      );
      files.writes.clear();
    });

    /// [change] is refused with [paths] as those that changed, and leaves everything as it is.
    Future<void> expectChanged(List<String> paths) async {
      await settle();
      final before = snapshot();

      final result = await changes.apply(change);
      await settle();

      expect(result.unsaved, 0);
      expect((result.refusal! as FilesChanged).paths, paths);
      expect(files.writes, isEmpty);
      expect(files.renames, isEmpty);
      expect(snapshot(), before);
      expect(changes.busy, isFalse);
    }

    test('a closed file has another text', () async {
      files.put(closed, 'theirs', notify: false);
      await expectChanged(<String>[closed]);
    });

    test('a closed file has other line breaks', () async {
      files.put(closed, 'Box a;\r\nBox b;\n', notify: false);
      await expectChanged(<String>[closed]);
    });

    test('a closed file is gone', () async {
      files.remove(closed, notify: false);
      await expectChanged(<String>[closed]);
    });

    test('a closed file is not text any more, another too large', () async {
      files.notText.add(closed);
      files.tooLarge.add(box);
      await expectChanged(<String>[closed, box]);
    });

    test('an open file was edited', () async {
      type(tab(clean)!, 'x');
      await expectChanged(<String>[clean]);
    });

    test('an open file with unsaved edits was edited further', () async {
      type(tab(dirty)!, 'x');
      await expectChanged(<String>[dirty]);
    });

    test('an open file changed on disk, and the watch has not told yet', () async {
      files.put(clean, 'theirs', notify: false);
      await expectChanged(<String>[clean]);
    });

    test('an open file was written again with the same text', () async {
      files.put(clean, 'Box c;\nclean\n', notify: false);
      await expectChanged(<String>[clean]);
    });

    for (final told in <bool>[true, false]) {
      test('an agent wrote an open file with a fold, '
          '${told ? 'which says so' : 'and the watch has not told yet'}', () async {
        files.put(clean, 'Box {\n1\n}\n');
        await settle();
        change = await replacing('Box', 'Crate', paths: <String>[closed, clean]);
        tab(clean)!.editing.collapseChunk(0, 2);
        files.put(clean, 'theirs', notify: told);

        await expectChanged(<String>[clean]);

        expect(files.files[clean], 'theirs');
        // A fold is no edit: the tab follows the disk as soon as it hears of the change.
        expect(tab(clean)!.changedOnDisk, isFalse);
        expect(tab(clean)!.editing.text, told ? 'theirs' : 'Box {\n1\n}\n');
      });
    }

    test('an open file is gone from disk', () async {
      files.remove(clean);
      await expectChanged(<String>[clean]);
    });

    test('the renamed file has unsaved edits', () async {
      final document = await tabs.open(box);
      type(document, 'x');
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[closed, box],
        rename: <String, String>{box: crate},
      );
      await expectChanged(<String>[box]);
    });

    test('several files changed: all are named', () async {
      files.put(closed, 'theirs', notify: false);
      type(tab(dirty)!, 'x');
      await expectChanged(<String>[closed, dirty]);
    });

    test('a file of the new name exists', () async {
      files.put(crate, 'theirs', notify: false);
      final before = snapshot();

      final result = await changes.apply(change);

      expect((result.refusal! as FileExists).path, crate);
      expect(files.writes, isEmpty);
      expect(snapshot(), before);
    });

    test('a tab still has the text of a deleted file of the new name', () async {
      files.put(crate, 'only here now', notify: false);
      await tabs.open(crate);
      files.remove(crate);
      await settle();
      final before = snapshot();

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as FileExists).path, crate);
      expect(files.writes, isEmpty);
      expect(snapshot(), before);
    });

    for (final (name, from, to) in <(String, String, String)>[
      ('is outside the project', '/q/a.dart', '/q/a.dart'),
      ('leaves the project by its path', '$root/../q/a.dart', '$root/../q/a.dart'),
      ('would be moved outside', closed, '/q/closed.dart'),
      ('is a link to a file outside', '$root/link.dart', '$root/link.dart'),
      ('is in a folder that is a link', '$root/shared/a.dart', '$root/shared/a.dart'),
    ]) {
      test('a file $name', () async {
        files.links.addAll(<String, String>{'$root/link.dart': '/q/a.dart', '$root/shared': '/q'});
        for (final path in <String>{'/q/a.dart', from}) {
          if (path != closed) files.put(path, 'Box', notify: false);
        }
        final before = snapshot();

        final result = await changes.apply(
          ProjectChange(<FileChangeStep>[
            ...change.files.skip(1),
            (from: from, to: to, before: files.files[from]!, after: 'Crate'),
          ]),
        );

        expect((result.refusal! as WriteFailed).path, from);
        expect(files.writes, isEmpty);
        expect(files.renames, isEmpty);
        expect(snapshot(), before);
      });
    }
  });

  group('a failure is put back when', () {
    const denied = io.FileSystemException('write', '', io.OSError('Permission denied', 13));
    late ProjectChange change;
    late Object before;

    setUp(() async {
      // Mixed line breaks: an open file that is put back has its own again.
      files.put(clean, 'Box c;\r\nclean\n', notify: false);
      await open();
      await tabs.open(box);
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[closed, clean, dirty, box],
        rename: <String, String>{box: crate},
      );
      before = snapshot();
    });

    /// [change] is refused because of [path], and everything is as before.
    Future<void> expectPutBack(String path, {String? reason}) async {
      final result = await changes.apply(change);
      await settle();

      final refusal = result.refusal! as WriteFailed;
      expect(refusal.path, path);
      expect(refusal.changedMeanwhile, isFalse);
      if (reason != null) expect(refusal.reason, reason);
      expect(refusal.notPutBack, isEmpty);
      expect(result.unsaved, 0);
      expect(snapshot(), before);
      for (final document in tabs.tabs) {
        expect(document.stamp, files.stamps[document.path], reason: document.path);
        expect(document.editing.canRedo, isFalse, reason: document.path);
      }
      expectQuiet();
      expect(changes.undoable(tab(clean)!), isNull);
      expect(changes.busy, isFalse);

      // Nothing is left over: it can be made now.
      files
        ..onWrite = null
        ..onRename = null;
      expect((await changes.apply(change)).refusal, isNull);
    }

    test('the rename of the file fails', () async {
      files.onRename = (_, _) => throw denied;
      await expectPutBack(box, reason: 'Permission denied');
    });

    // The renamed file is written first (under its new name), then the closed, then the open one.
    for (final (index, (written, path)) in <(String, String)>[
      (crate, box),
      (closed, closed),
      (clean, clean),
    ].indexed) {
      test('write ${index + 1} fails', () async {
        files.onWrite = (path) {
          if (path == written && files.writes.length == index) throw denied;
        };
        await expectPutBack(path, reason: 'Permission denied');
      });
    }

    test('a program that `write` starts cannot be run', () async {
      files.onWrite = (path) {
        if (path == clean && files.writes.length == 2) {
          throw const io.ProcessException('/bin/chmod', <String>[], 'no such program');
        }
      };
      await expectPutBack(clean);
    });

    test('an agent writes a file between the check and the write: its text stays', () async {
      files.onWrite = (path) {
        if (path == closed && files.writes.length == 1) files.put(closed, 'theirs');
      };

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as WriteFailed).path, closed);
      expect((result.refusal! as WriteFailed).changedMeanwhile, isTrue);
      expect(files.files[closed], 'theirs');
      files.put(closed, 'Box a;\nBox b;\n');
      await settle();
      expect(snapshot(), before);
    });

    test('an agent writes a file that was written already: its text stays', () async {
      files.onWrite = (path) {
        if (path != clean || files.files[closed] == 'theirs') return;
        files.put(closed, 'theirs');
        throw denied;
      };

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as WriteFailed).path, clean);
      expect((result.refusal! as WriteFailed).reason, 'Permission denied');
      expect((result.refusal! as WriteFailed).notPutBack, <String>[closed]);
      expect(files.files[closed], 'theirs');
      files.put(closed, 'Box a;\nBox b;\n');
      await settle();
      expect(snapshot(), before);
    });

    for (final path in <String>[clean, dirty, box]) {
      test('${p.basename(path)} is typed in meanwhile: the typing stays', () async {
        files.onWrite = (written) {
          if (written == clean && files.writes.length == 2) type(tab(path)!, 'typed');
        };
        final text = tab(path)!.editing.text;

        final result = await changes.apply(change);
        await settle();

        expect((result.refusal! as WriteFailed).path, path);
        expect((result.refusal! as WriteFailed).changedMeanwhile, isTrue);
        expect(tab(path)!.editing.text, '${text}typed');
        expect(tab(path)!.dirty, isTrue);
        expectQuiet();
        final document = tab(path)!;
        for (var i = 0; i < 'typed'.length; i++) {
          document.editing.deleteBackward();
        }
        expect(snapshot(), before);
      });
    }

    test('a file with unsaved edits is closed meanwhile', () async {
      files.onWrite = (path) {
        if (path == clean) tabs.close(dirty, discard: true);
      };

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as WriteFailed).path, dirty);
      expect((result.refusal! as WriteFailed).changedMeanwhile, isTrue);
      expect(files.files, <String, String>{
        closed: 'Box a;\nBox b;\n',
        clean: 'Box c;\r\nclean\n',
        dirty: 'Box d;\ndirty\n',
        box: 'class Box {}\nend\n',
      });
      expectQuiet();
    });

    test('putting back fails too: the rest is put back, the first reason told', () async {
      files.onWrite = (path) {
        if (path == clean) throw denied;
        if (path == closed && files.files[closed]!.contains('Crate')) {
          throw const io.FileSystemException('another reason');
        }
      };

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as WriteFailed).path, clean);
      expect((result.refusal! as WriteFailed).reason, 'Permission denied');
      expect((result.refusal! as WriteFailed).notPutBack, <String>[closed]);
      expect(files.files[closed], 'Crate a;\nCrate b;\n');
      files.put(closed, 'Box a;\nBox b;\n', notify: false);
      expect(snapshot(), before);
      expect(changes.busy, isFalse);
    });

    test('the renamed file has neither its text nor its name back: it is told once', () async {
      files
        ..onWrite = (path) {
          if (path == clean) throw denied;
          if (path == crate && files.files[crate]!.contains('Crate')) throw denied;
        }
        ..onRename = (from, _) {
          if (from == crate) throw denied;
        };

      final result = await changes.apply(change);
      await settle();

      expect((result.refusal! as WriteFailed).path, clean);
      expect((result.refusal! as WriteFailed).notPutBack, <String>[box]);
      expect(files.files[closed], 'Box a;\nBox b;\n');
      expect(files.files[crate], 'class Crate {}\nend\n');
    });

    test('putting back fails with something nobody expects: the rest is put back', () async {
      files.onWrite = (path) {
        if (path == clean) throw denied;
        if (path == closed && files.files[closed]!.contains('Crate')) throw StateError('a bug');
      };

      await expectLater(changes.apply(change), throwsStateError);
      await settle();

      expect(changes.busy, isFalse);
      expect(files.files[box], 'class Box {}\nend\n');
      files.onWrite = null;
      type(tab(clean)!, 'x');
      await tabs.save(tab(clean)!);
      expect(tab(clean)!.dirty, isFalse);
    });

    test('an open file cannot be put back: its tab shows what is on disk', () async {
      final use = await tabs.open(closed);
      change = await replacing('Box', 'Crate', paths: <String>[closed, clean]);
      files.onWrite = (path) {
        if (path == clean || files.files[closed]!.contains('Crate')) throw denied;
      };

      expect((await changes.apply(change)).refusal, isA<WriteFailed>());
      await settle();

      expect(files.files[closed], 'Crate a;\nCrate b;\n');
      expect(use.editing.text, 'Crate a;\nCrate b;\n');
      expect(use.dirty, isFalse);
    });

    test(
      'nothing can be put back, for reasons nobody expects: the next change can be made',
      () async {
        files.onWrite = (path) {
          if (path == clean) throw denied;
          if (files.files[path]!.contains('Crate')) throw StateError('a bug');
        };

        await expectLater(changes.apply(change), throwsStateError);
        await settle();

        expect(changes.busy, isFalse);
        files.onWrite = null;
        final next = await replacing('Box', 'Chest', paths: <String>[clean]);
        expect((await changes.apply(next)).refusal, isNull);
      },
    );

    test('a write fails with something nobody expects, which is thrown on', () async {
      files.onWrite = (path) {
        if (path == clean) throw StateError('a bug');
      };

      await expectLater(changes.apply(change), throwsStateError);
      await settle();

      expect(snapshot(), before);
      expect(changes.busy, isFalse);
      expectQuiet();
    });
  });

  group('a file opened while the change is made', () {
    const denied = io.FileSystemException('write', '', io.OSError('Permission denied', 13));
    late ProjectChange change;

    setUp(() async {
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[closed, clean, box],
        rename: <String, String>{box: crate},
      );
    });

    /// Runs [action] once, before the write of [path].
    void beforeWriteOf(String path, Future<void> Function() action) {
      var done = false;
      files.onWrite = (written) async {
        if (written != path || done) return;
        done = true;
        await action();
      };
    }

    /// The only tab shows [path] with [text], and a later edit of it can be saved.
    Future<void> expectShown(String path, String text) async {
      final document = tabs.tabs.single;
      // At once, not only when the watch tells.
      if (document.path == crate) expect(document.editing.text, text);
      await settle();
      expect((tabs.tabs.single, document.path, document.editing.text), (document, path, text));
      expect(document.dirty, isFalse);
      expect(document.stamp, files.stamps[path]);
      expectQuiet();
      type(document, 'x');
      await tabs.save(document);
      expect(files.files[path], '${text}x');
    }

    test('before it is renamed: its tab has the new name', () async {
      files.onRename = (from, _) => tabs.open(from);

      expect((await changes.apply(change)).refusal, isNull);

      await expectShown(crate, 'class Crate {}\nend\n');
    });

    test('after it was renamed, before it is written: its tab has the new text', () async {
      beforeWriteOf(crate, () => tabs.open(crate));

      expect((await changes.apply(change)).refusal, isNull);

      await expectShown(crate, 'class Crate {}\nend\n');
    });

    test('by both names: one tab is left', () async {
      files.onRename = (from, _) => tabs.open(from);
      beforeWriteOf(crate, () => tabs.open(crate));

      expect((await changes.apply(change)).refusal, isNull);

      await expectShown(crate, 'class Crate {}\nend\n');
    });

    for (final (name, path) in <(String, String)>[('before', closed), ('after', clean)]) {
      test('$name it is written: it shows the new text', () async {
        beforeWriteOf(path, () => tabs.open(closed));

        expect((await changes.apply(change)).refusal, isNull);

        await expectShown(closed, 'Crate a;\nCrate b;\n');
      });
    }

    test('and typed in after it was written: the typing is on top of the new text', () async {
      beforeWriteOf(clean, () async => type(await tabs.open(closed), 'typed'));

      expect(await changes.apply(change), (refusal: null, unsaved: 1));
      await settle();

      expect(tab(closed)!.editing.text, 'Crate a;\nCrate b;\ntyped');
      expectQuiet();
    });

    test('and typed in before it is written: the change is taken back, the typing stays', () async {
      beforeWriteOf(closed, () async => type(await tabs.open(closed), 'typed'));

      final refusal = (await changes.apply(change)).refusal! as WriteFailed;
      await settle();

      expect(refusal.path, closed);
      expect(refusal.notPutBack, isEmpty);
      expect(files.files[closed], 'Box a;\nBox b;\n');
      expect(files.files[box], 'class Box {}\nend\n');
      expect(tab(closed)!.editing.text, 'Box a;\nBox b;\ntyped');
      expectQuiet();
      await tabs.save(tab(closed)!);
      expect(files.files[closed], 'Box a;\nBox b;\ntyped');
    });

    test('by its new name and typed in before it is written: the typing stays', () async {
      beforeWriteOf(crate, () async => type(await tabs.open(crate), 'typed'));

      expect(((await changes.apply(change)).refusal! as WriteFailed).path, box);
      await settle();

      expect(files.files[box], 'class Box {}\nend\n');
      expect(files.files[crate], isNull);
      expect(tab(crate)!.editing.text, 'class Box {}\nend\ntyped');
      expect(tab(crate)!.deleted, isTrue);
    });

    test('and folded: it is not counted as unsaved', () async {
      beforeWriteOf(clean, () async => (await tabs.open(closed)).editing.collapseChunk(0, 2));

      expect(await changes.apply(change), (refusal: null, unsaved: 0));
    });

    test('with the new text, and then the change fails: it shows the old text again', () async {
      beforeWriteOf(clean, () async {
        await tabs.open(closed);
        throw denied;
      });

      expect((await changes.apply(change)).refusal, isA<WriteFailed>());

      await expectShown(closed, 'Box a;\nBox b;\n');
    });

    test(
      'and read during its write: the changed text is never saved when it is put back',
      () async {
        // The stamp is from before the write, the text from after it.
        final gate = Completer<void>();
        late Future<CodeDocument> opened;
        files.onWrite = (path) async {
          if (path == closed && files.writes.length == 1) {
            files.onRead = (_) => gate.future;
            opened = tabs.open(closed);
            files.onRead = null;
          } else if (path == clean && !gate.isCompleted) {
            gate.complete();
            await opened;
          }
        };

        expect((await changes.apply(change)).refusal, isA<WriteFailed>());

        final document = await opened;
        expect(files.files[closed], 'Box a;\nBox b;\n');
        expect(document.editing.text, 'Crate a;\nCrate b;\n');
        expect(document.stamp, isNot(files.stamps[closed]));
        type(document, 'x');
        await expectLater(tabs.save(document), throwsA(isA<FileChangedOnDiskException>()));
        await settle();
        expect(files.files[closed], 'Box a;\nBox b;\n');
        expect(document.changedOnDisk, isTrue);
      },
    );

    test('again after its tab was closed: it shows the new text', () async {
      await tabs.open(clean);
      beforeWriteOf(clean, () async {
        tabs.close(clean);
        await tabs.open(clean);
      });

      expect((await changes.apply(change)).refusal, isNull);

      await expectShown(clean, 'Crate c;\nclean\n');
    });
  });

  group('while a change is made', () {
    test('a save that runs already ends first', () async {
      await open();
      final change = await replacing('Box', 'Crate');
      files.onWrite = (_) => settle();

      final saving = tab(dirty)!.save();
      final result = await changes.apply(change);
      await saving;
      await settle();

      expect(result, (refusal: null, unsaved: 0));
      expect(files.files[dirty], 'Crate d;\ndirty\nmine');
      expect(tab(dirty)!.dirty, isFalse);
      expectQuiet();
    });

    test('a clean file closed meanwhile is changed on disk', () async {
      await open();
      final change = await replacing('Box', 'Crate');
      files.onWrite = (path) {
        if (path == clean) tabs.close(clean);
      };

      final result = await changes.apply(change);

      expect(result, (refusal: null, unsaved: 1));
      expect(files.files[clean], 'Crate c;\nclean\n');
      expect(tab(clean), isNull);
    });

    test('⌘S waits for it and writes the changed text', () async {
      await open();
      final change = await replacing('Box', 'Crate');
      Future<void>? saved;
      files.onWrite = (path) {
        if (path == closed) saved = tabs.save(tab(dirty)!);
      };

      final result = await changes.apply(change);
      await saved;
      await settle();

      expect(result.refusal, isNull);
      expect(files.files[dirty], 'Crate d;\ndirty\nmine');
      expect(tab(dirty)!.dirty, isFalse);
      expectQuiet();
    });

    test('the watch reports each write at once: nothing is reloaded or marked', () async {
      await open();
      final document = await tabs.open(box);
      final change = await replacing(
        'Box',
        'Crate',
        paths: <String>[closed, clean, dirty, box],
        rename: <String, String>{box: crate},
      );
      final read = <String>[];
      // The events of the writes so far arrive, and are looked at, before the next write.
      files.onWrite = (_) => settle();

      final result = await changes.apply(change);
      files.onRead = (path) {
        read.add(path);
        return null;
      };
      await settle();

      expect(result.refusal, isNull);
      expect(read, isEmpty);
      expect(document.disposed, isTrue);
      expect(tab(crate)!.editing.text, 'class Crate {}\nend\n');
      expectQuiet();
      expect((await changes.undo(change)).refusal, isNull);
      await settle();
      expect(tab(box)!.editing.text, 'class Box {}\nend\n');
      expect(tab(clean)!.editing.canRedo, isTrue);
      expectQuiet();
    });

    for (final unsaved in <bool>[false, true]) {
      test('the Code view is closed ${unsaved ? 'with' : 'without'} unsaved edits: '
          '${unsaved ? 'no file' : 'every file'} is changed', () async {
        await tabs.open(clean);
        if (unsaved) type(await tabs.open(dirty), 'mine');
        final change = await replacing('Box', 'Crate');
        final before = Map<String, String>.of(files.files);
        files.onWrite = (path) {
          if (path == clean && !viewClosed) closeView();
        };

        final making = changes.apply(change);
        await changes.idle;

        expect((await making).refusal, unsaved ? isA<WriteFailed>() : isNull);
        expect(files.files, <String, String>{
          for (final MapEntry(:key, :value) in before.entries)
            key: unsaved || key == box ? value : value.replaceAll('Box', 'Crate'),
        });
      });
    }
  });

  group('undo and redo', () {
    late ProjectChange change;

    setUp(() async {
      await open();
      change = await replacing('Box', 'Crate');
    });

    test('undo, redo and undo again bring back every file', () async {
      Object texts() => (
        Map<String, String>.of(files.files),
        <Object>[for (final tab in tabs.tabs) (tab.path, tab.editing.text, tab.dirty)],
      );
      final before = texts().toString();
      expect(await changes.apply(change), (refusal: null, unsaved: 1));
      final after = texts().toString();
      expect(after, isNot(before));

      for (var i = 0; i < 2; i++) {
        expect(changes.undoable(tab(clean)!), same(change));
        expect(changes.redoable(tab(clean)!), isNull);
        expect(await changes.undo(change), (refusal: null, unsaved: 1));
        await settle();
        expect(texts().toString(), before);
        expectQuiet();

        expect(changes.undoable(tab(clean)!), isNull);
        expect(changes.redoable(tab(clean)!), same(change));
        expect(changes.redoable(tab(dirty)!), same(change));
        expect(await changes.redo(change), (refusal: null, unsaved: 1));
        await settle();
        expect(texts().toString(), after);
        expectQuiet();
      }
    });

    test("the editor's own steps are used: older ones are still there", () async {
      final editing = tab(dirty)!.editing;
      await changes.apply(change);
      await changes.undo(change);
      expect(editing.text, 'Box d;\ndirty\nmine');

      editing.undo();
      expect(editing.text, 'Box d;\ndirty\n');
      editing.redo();
      expect(changes.redoable(tab(dirty)!), same(change));
      await changes.redo(change);
      expect(editing.text, 'Crate d;\ndirty\nmine');
      expect(editing.canRedo, isFalse);
    });

    test('a caret moved after typing was undone does not leave the change in the way', () async {
      final document = tab(dirty)!;
      await changes.apply(change);
      type(document, 'x');
      document.editing
        ..undo()
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 0);

      await changes.undo(change);
      document.editing.undo();

      expect(document.editing.text, 'Box d;\ndirty\n');
    });

    test('a refused undo names the file and changes nothing', () async {
      await changes.apply(change);
      files.put(closed, 'theirs');
      await settle();
      final before = snapshot();

      final result = await changes.undo(change);

      expect((result.refusal! as FilesChanged).paths, <String>[closed]);
      expect(snapshot(), before);
      expect(changes.undoable(tab(clean)!), same(change));
    });

    test('an undo is refused when an agent wrote an open file with a fold', () async {
      files.put(clean, 'Box {\n1\n}\n');
      await settle();
      change = await replacing('Box', 'Crate', paths: <String>[closed, clean]);
      await changes.apply(change);
      tab(clean)!.editing.collapseChunk(0, 2);
      files.put(clean, 'theirs');
      await settle();
      final before = snapshot();

      final result = await changes.undo(change);

      expect((result.refusal! as FilesChanged).paths, <String>[clean]);
      expect(snapshot(), before);
    });

    test('a file opened, closed or saved in between fits', () async {
      await changes.apply(change);
      await tabs.save(tab(dirty)!);
      expect(tabs.close(dirty), isTrue);
      expect(tabs.close(clean), isTrue);
      final document = await tabs.open(closed);
      expect(changes.undoable(document), same(change));

      expect(await changes.undo(change), (refusal: null, unsaved: 0));

      expect(files.files, containsPair(closed, 'Box a;\nBox b;\n'));
      expect(files.files, containsPair(clean, 'Box c;\nclean\n'));
      expect(files.files, containsPair(dirty, 'Box d;\ndirty\nmine'));
      expect(document.editing.text, 'Box a;\nBox b;\n');
      expect(document.dirty, isFalse);
    });

    test('a file with mixed line breaks fits after its tab was closed', () async {
      create(<String, String>{clean: 'Box\r\nBox\r\nBox\nend', closed: 'Box\rBox\n'});
      await tabs.open(clean);
      change = await replacing('Box', 'Crate', paths: <String>[clean, closed]);
      await changes.apply(change);
      tabs.close(clean);

      expect((await changes.undo(change)).refusal, isNull);

      expect(files.files[clean], 'Box\r\nBox\r\nBox\r\nend');
      expect(files.files[closed], 'Box\rBox\n');
    });

    test('two changes are undone one after the other, the newest first', () async {
      await changes.apply(change);
      final second = await replacing('Crate', 'Chest', paths: <String>[closed, clean]);
      await changes.apply(second);

      expect(changes.undoable(tab(clean)!), same(second));
      // As the first one left it, but another file is not.
      expect(changes.undoable(tab(dirty)!), same(change));
      expect(((await changes.undo(change)).refusal! as FilesChanged).paths, <String>[
        closed,
        clean,
      ]);

      await changes.undo(second);
      expect(changes.undoable(tab(clean)!), same(change));
      expect(changes.redoable(tab(clean)!), same(second));
      await changes.undo(change);
      expect(changes.undoable(tab(clean)!), isNull);
      expect(changes.redoable(tab(clean)!), same(change));
      await changes.redo(change);
      expect(changes.redoable(tab(clean)!), same(second));
      await changes.redo(second);
      expect(files.files[closed], 'Chest a;\nChest b;\n');
    });

    test('there and back again: each undo takes back the newest', () async {
      await changes.apply(change);
      final back = await replacing('Crate', 'Box');
      await changes.apply(back);
      final again = await replacing('Box', 'Crate');
      await changes.apply(again);

      for (final expected in <ProjectChange>[again, back, change]) {
        final undoable = changes.undoable(tab(clean)!);
        expect(undoable, same(expected));
        await changes.undo(undoable!);
      }
      for (final expected in <ProjectChange>[change, back, again]) {
        final redoable = changes.redoable(tab(clean)!);
        expect(redoable, same(expected));
        await changes.redo(redoable!);
      }
    });

    test('an eleventh change drops the first', () async {
      final made = <ProjectChange>[];
      for (var i = 0; i <= ProjectChanges.kept; i++) {
        final next = await replacing(
          i == 0 ? 'Box' : 'Box$i',
          'Box${i + 1}',
          paths: <String>[closed, clean],
        );
        made.add(next);
        expect((await changes.apply(next)).refusal, isNull);
      }

      final document = tab(clean)!;
      for (final expected in made.reversed.take(ProjectChanges.kept)) {
        expect(changes.undoable(document), same(expected));
        await changes.undo(expected);
      }
      expect(document.editing.text, 'Box1 c;\nclean\n');
      expect(changes.undoable(document), isNull);
    });

    test('typing hides the change until it is undone', () async {
      await changes.apply(change);
      final document = tab(clean)!;

      type(document, 'x');
      expect(changes.undoable(document), isNull);
      expect(changes.undoable(tab(dirty)!), same(change));
      document.editing.undo();
      expect(changes.undoable(document), same(change));
    });

    test('after an undo typing ends the redo here: the next ⇧⌘Z is that of the typing', () async {
      await changes.apply(change);
      await changes.undo(change);
      final document = tab(clean)!;

      type(document, 'x');
      document.editing.undo();
      expect(document.editing.text, 'Box c;\nclean\n');
      expect(changes.redoable(document), isNull);

      // From another file it still works, and here it is one step.
      expect(changes.redoable(tab(dirty)!), same(change));
      expect((await changes.redo(change)).refusal, isNull);
      expect(document.editing.text, 'Crate c;\nclean\n');
      expect(document.dirty, isFalse);
    });

    test('the same in a file that was opened after the undo', () async {
      await changes.apply(change);
      await changes.undo(change);
      final document = await tabs.open(closed);
      expect(changes.redoable(document), same(change));

      document.editing
        ..replaceSelection('x')
        ..undo();

      expect(document.editing.text, 'Box a;\nBox b;\n');
      expect(changes.redoable(document), isNull);
    });

    test('a released file goes its own way, the others do not', () async {
      await changes.apply(change);
      changes.release(tab(clean)!, change);

      expect(changes.undoable(tab(clean)!), isNull);
      expect(changes.undoable(tab(dirty)!), same(change));
      tab(clean)!.editing
        ..undo()
        ..redo();
      expect(changes.undoable(tab(clean)!), isNull);

      // Undone everywhere from another file, it is part of it again.
      expect((await changes.undo(change)).refusal, isNull);
      expect(changes.redoable(tab(clean)!), same(change));
    });

    test('a change of one file is written but not kept', () async {
      final one = await replacing('Box', 'Crate', paths: <String>[clean]);

      expect(await changes.apply(one), (refusal: null, unsaved: 0));

      expect(files.files[clean], 'Crate c;\nclean\n');
      expect(changes.undoable(tab(clean)!), isNull);
      tab(clean)!.editing.undo();
      expect(tab(clean)!.editing.text, 'Box c;\nclean\n');
      expect(changes.redoable(tab(clean)!), isNull);
    });

    test('a failed undo leaves the change done', () async {
      await changes.apply(change);
      await settle();
      final before = snapshot();
      files.onWrite = (path) {
        if (path == clean) throw const io.FileSystemException('no');
      };

      expect((await changes.undo(change)).refusal, isA<WriteFailed>());
      await settle();

      expect(snapshot(), before);
      expect(changes.undoable(tab(clean)!), same(change));
      expect(changes.redoable(tab(clean)!), isNull);
    });
  });

  group('a renamed file', () {
    late ProjectChange change;

    setUp(() async {
      await tabs.open(clean);
      await tabs.open(box, line: 2, column: 2);
      await tabs.open(dirty);
      tabs.activate(box);
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[clean, box],
        rename: <String, String>{box: crate},
      );
    });

    test('keeps its tab, place and caret; an undo brings the old one back', () async {
      const caret = CodeLineSelection.collapsed(index: 1, offset: 2);
      final renamed = <(String, String)>[];
      changes.onRenamed = (from, to) => renamed.add((from, to));

      expect((await changes.apply(change)).refusal, isNull);
      await settle();

      expect(files.files.keys, isNot(contains(box)));
      expect(files.files[crate], 'class Crate {}\nend\n');
      expect(tabs.tabs.map((tab) => tab.path), <String>[clean, crate, dirty]);
      expect(tabs.active, same(tab(crate)));
      expect(tabs.active!.editing.text, 'class Crate {}\nend\n');
      expect(tabs.active!.editing.selection, caret);
      expect(tabs.active!.stamp, files.stamps[crate]);
      expect(tabs.active!.dirty, isFalse);
      expectQuiet();
      expect(changes.undoable(tab(crate)!), same(change));

      expect((await changes.undo(change)).refusal, isNull);
      await settle();

      expect(files.files.keys, isNot(contains(crate)));
      expect(files.files[box], 'class Box {}\nend\n');
      expect(tabs.tabs.map((tab) => tab.path), <String>[clean, box, dirty]);
      expect(tabs.active, same(tab(box)));
      expect(tabs.active!.editing.selection, caret);
      expectQuiet();
      expect(changes.redoable(tab(box)!), same(change));
      expect(renamed, <(String, String)>[(box, crate), (crate, box)]);
    });

    test('that is not open is renamed too; alone it is kept for undo', () async {
      tabs.close(box);
      change = await replacing(
        'Box',
        'Crate',
        paths: <String>[box],
        rename: <String, String>{box: crate},
      );

      await changes.apply(change);
      expect(files.files[crate], 'class Crate {}\nend\n');
      final document = await tabs.open(crate);
      expect(changes.undoable(document), same(change));
      await changes.undo(change);

      expect(files.files[box], 'class Box {}\nend\n');
      expect(tab(box)!.editing.text, 'class Box {}\nend\n');
    });

    test('whose text stays is only renamed', () async {
      change = ProjectChange(<FileChangeStep>[
        (from: box, to: crate, before: files.files[box]!, after: files.files[box]!),
      ]);

      expect((await changes.apply(change)).refusal, isNull);

      expect(files.writes, isEmpty);
      expect(files.renames, <(String, String)>[(box, crate)]);
      expect(tab(crate)!.dirty, isFalse);
    });

    test('is not undone onto a new file of the old name', () async {
      await changes.apply(change);
      files.put(box, 'new', notify: false);

      expect(((await changes.undo(change)).refusal! as FileExists).path, box);
      expect(files.files[box], 'new');
    });
  });

  group('on a real disk', () {
    late io.Directory folder;
    late CodeWorkspace workspace;

    setUp(() async {
      folder = io.Directory(
        io.Directory.systemTemp.createTempSync('project_changes_').resolveSymbolicLinksSync(),
      );
      for (final (name, text) in <(String, String)>[
        ('Box.dart', 'class Box {}\n'),
        ('use.dart', "import 'Box.dart';\r\nBox a;\n"),
        ('main.dart', "import 'Box.dart';\nBox b;\n"),
      ]) {
        io.File(p.join(folder.path, name)).writeAsStringSync(text);
      }
      workspace = CodeWorkspace(
        projectId: 1,
        root: folder.path,
        files: CodeFilesRepositoryImpl(
          environment: const ShellEnvironment(<String, String>{'PATH': '/usr/bin:/bin'}),
        ),
        state: MemoryCodeViewStateRepository(),
      );
      // FSEvents needs a moment before it reports.
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    tearDown(() async {
      await workspace.close();
      folder.deleteSync(recursive: true);
    });

    for (final name in <String>['box.dart', 'crate.dart']) {
      test('Box.dart becomes $name and Box.dart again, and the tabs hear nothing', () async {
        String path(String name) => p.join(folder.path, name);
        List<String> onDisk() =>
            folder.listSync().map((entity) => p.basename(entity.path)).toList()..sort();
        List<String> inTree() => switch (workspace.tree.state) {
          FileTree$LoadedState(:final rows) => rows.map((row) => row.node.name).toList()..sort(),
          _ => const <String>[],
        };
        Future<void> heard() => Future<void>.delayed(const Duration(milliseconds: 600));
        final tabs = workspace.tabs;
        await tabs.open(path('main.dart'));
        await tabs.open(path('Box.dart'));
        final step = ProjectChange(<FileChangeStep>[
          for (final file in <String>['Box.dart', 'use.dart', 'main.dart'])
            await () async {
              final before = await workspace.changes.textOf(path(file));
              return (
                from: path(file),
                to: path(file == 'Box.dart' ? name : file),
                before: before,
                after: before.replaceAll('Box.dart', name).replaceAll('Box ', 'Crate '),
              );
            }(),
        ]);

        expect((await workspace.changes.apply(step)).refusal, isNull);
        await heard();

        expect(onDisk(), (<String>[name, 'main.dart', 'use.dart'])..sort());
        expect(inTree(), onDisk());
        expect(io.File(path('use.dart')).readAsStringSync(), "import '$name';\r\nCrate a;\n");
        expect(io.File(path('main.dart')).readAsStringSync(), "import '$name';\nCrate b;\n");
        expect(tabs.tabs.map((tab) => p.basename(tab.path)), <String>['main.dart', name]);
        for (final tab in tabs.tabs) {
          expect((tab.dirty, tab.deleted, tab.changedOnDisk), (false, false, false));
          expect(io.File(tab.path).readAsStringSync(), tab.editing.text);
        }

        expect((await workspace.changes.undo(step)).refusal, isNull);
        await heard();

        expect(onDisk(), <String>['Box.dart', 'main.dart', 'use.dart']);
        expect(inTree(), onDisk());
        expect(io.File(path('use.dart')).readAsStringSync(), "import 'Box.dart';\r\nBox a;\n");
        for (final tab in tabs.tabs) {
          expect((tab.dirty, tab.deleted, tab.changedOnDisk), (false, false, false));
          expect(io.File(tab.path).readAsStringSync(), tab.editing.text);
        }
      });
    }
  });

  test('random changes with random failures are made whole or not at all', () async {
    final random = Random(20261224);
    const breaks = <String>['\n', '\r\n', '\r'];
    var made = 0;
    var refused = 0;
    var lost = 0;

    for (var round = 0; round < 300; round++) {
      final paths = <String>[for (var i = 0; i <= random.nextInt(6); i++) '$root/f$i.dart'];
      create(<String, String>{
        for (final path in paths)
          path: <String>[
            for (var line = 0; line < random.nextInt(8); line++)
              '${'Box ' * random.nextInt(3)}$line${breaks[random.nextInt(3)]}',
          ].join(),
      });
      for (final path in paths) {
        if (random.nextInt(3) == 0) continue;
        final document = await tabs.open(path);
        if (random.nextInt(3) == 0) type(document, ' Box mine');
        if (random.nextBool() && document.editing.codeLines.length > 3) {
          document.editing.collapseChunk(0, 3);
        }
      }

      // What fails: a write, an agent's change of a file, or the user's typing in a tab; now and then
      // the next writes too, which put the files back. Meanwhile files are opened.
      Future<void> Function() failAtRandom() {
        // An open whose read lasts longer than a write: an old stamp with the new text.
        (String, Future<void>)? opening;
        Future<void> opened() async {
          final (path, tab) = opening!;
          opening = null;
          await tab;
          // The watch tells of a write during the read only after it.
          files.emit(path, FileChangeKind.modified);
        }

        final again = random.nextBool();
        var writes = random.nextInt(paths.length * 2 + 1);
        final kind = random.nextInt(again ? 2 : 4);
        files.onWrite = (path) async {
          if (random.nextBool()) await settle();
          if (opening != null) await opened();
          if (random.nextInt(4) == 0) {
            await tabs.open(files.files.keys.elementAt(random.nextInt(files.files.length)));
          } else if (random.nextInt(4) == 0) {
            final slow = random.nextBool() ? path : files.files.keys.first;
            files.onRead = (_) => settle();
            opening = (
              slow,
              // It can be renamed meanwhile.
              tabs.open(slow).then<void>((_) {}, onError: (Object _) {}),
            );
            files.onRead = null;
          }
          writes--;
          if (again ? writes >= 0 : writes != -1) return;
          switch (kind) {
            case 0:
              throw const io.FileSystemException('random');
            case 1:
              files.put(path, 'Box theirs');
            case 2 when tabs.tabs.isNotEmpty:
              type(tabs.tabs[random.nextInt(tabs.tabs.length)], ' Box typed');
          }
        };
        files.onRename = (from, _) async {
          if (random.nextInt(4) == 0) await tabs.open(from);
          if (kind == 3) throw const io.FileSystemException('random');
        };
        return () async => opening == null ? null : await opened();
      }

      /// Tabs that say "changed on disk" for a good reason, until the round ends.
      final conflicts = <String>{};

      /// Whether the tab of [path] has another text than the disk.
      bool unsaved(String path) => switch (tab(path)) {
        null => false,
        final document =>
          !files.files.containsKey(path) ||
              withLineFeeds(document.editing.text) != withLineFeeds(files.files[path]!),
      };

      final renamed = random.nextBool() && !unsaved(paths.first) ? paths.first : null;
      final change = await replacing(
        'Box',
        'Crate',
        paths: paths,
        rename: <String, String>{?renamed: '$root/renamed.dart'},
      );

      /// Makes [step] with [make] and checks each file against it; `null` when a file could not be
      /// put back.
      Future<bool?> check(
        ProjectChange step,
        Future<ProjectChangeResult> Function(ProjectChange change) make,
      ) async {
        await settle();
        final before = Map<String, String>.of(files.files);
        final shown = <String, (String, bool)>{
          for (final CodeDocument(:path, :editing) in tabs.tabs)
            path: (withLineFeeds(editing.text), unsaved(path)),
        };
        final reason = 'round $round, ${step.files}';
        var mustRefuse = false;
        String? untold;
        if (random.nextInt(4) == 0) {
          // An agent wrote a file; the watch tells it now or only after the change.
          final (:from, to: _, before: planned, after: _) =
              step.files[random.nextInt(step.files.length)];
          if (files.files.containsKey(from)) {
            final told = random.nextBool();
            files.put(from, 'Box theirs', notify: told);
            if (!told) untold = from;
            if (random.nextBool()) await settle();
            before[from] = 'Box theirs';
            mustRefuse = !(shown[from]?.$2 ?? false) && withLineFeeds(planned) != 'Box theirs';
          }
        }
        final opened = random.nextBool() ? failAtRandom() : null;
        final result = await make(step);
        await opened?.call();
        files
          ..onWrite = null
          ..onRename = null;
        if (untold != null) files.emit(untold, FileChangeKind.modified);
        await settle();
        final done = result.refusal == null;
        if (mustRefuse) expect(result.refusal, isA<ProjectChangeRefusal>(), reason: reason);
        if (result.refusal case WriteFailed(path: final failed, :final notPutBack)) {
          for (final (:from, to: _, before: _, after: _) in step.files) {
            if (files.files[from] == before[from] || notPutBack.contains(from)) continue;
            // An agent was faster than this write: nothing of ours to put back.
            expect((from, files.files[from]), (failed, 'Box theirs'), reason: reason);
          }
          if (notPutBack.isNotEmpty) {
            lost++;
            return null;
          }
        }
        for (final (:from, :to, before: _, :after) in step.files) {
          final path = done ? to : from;
          final onDisk = files.files[path];
          final document = tab(path);
          if (from != to) expect(files.files[done ? from : to], isNull, reason: reason);
          expect(tab(done && from != to ? from : path), done && from != to ? isNull : document);
          final theirs = onDisk == 'Box theirs';
          if (document == null) {
            if (!theirs) expect(onDisk, done ? after : before[from], reason: reason);
            continue;
          }
          final (text, unsaved) = shown[from] ?? (withLineFeeds(before[from]!), false);
          final wanted = done ? withLineFeeds(after) : text;
          final now = withLineFeeds(document.editing.text);
          if (theirs && !unsaved) continue;
          if (!done && shown[from] == null && document.changedOnDisk) {
            // Opened with the new text and typed in before the file was put back: it says so.
            expect(now, matches('^${RegExp.escape(withLineFeeds(after))}( Box typed)+\$'));
            conflicts.add(path);
            continue;
          }
          // The user's typing stays on top of the text.
          expect(now, matches('^${RegExp.escape(wanted)}( Box typed)*\$'), reason: reason);
          if (now == wanted && !unsaved) {
            expect(document.stamp, files.stamps[path], reason: reason);
            expect(withLineFeeds(onDisk!), now, reason: reason);
          } else if (unsaved && !theirs) {
            expect(onDisk, before[from], reason: reason);
          }
          if (!theirs && !conflicts.contains(path)) {
            expect(document.changedOnDisk, isFalse, reason: reason);
            expect(document.deleted, isFalse, reason: reason);
          }
        }
        done ? made++ : refused++;
        return done;
      }

      var done = false;
      final kept = change.files.length > 1 || renamed != null;
      for (var i = 0; i < 4; i++) {
        final made = done
            ? await check(change.reversed, (_) => changes.undo(change))
            : await check(change, i == 0 || !kept ? changes.apply : changes.redo);
        if (made == null) break;
        if (made) done = !done;
      }
    }
    expect(made, greaterThan(200));
    expect(refused, greaterThan(200));
    expect(lost, greaterThan(10));
  });
}
