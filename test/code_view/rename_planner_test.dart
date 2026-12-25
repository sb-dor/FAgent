import 'dart:math';

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/controller/rename_planner.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');

/// The place of the character [offset] of [text].
LspPosition _positionOf(String text, int offset) {
  final above = text.substring(0, offset).split(_lineBreak);
  return LspPosition(line: above.length - 1, character: above.last.length);
}

/// Every match of [what] in [text] becomes [to].
List<LspTextEdit> _all(String text, Pattern what, String to) => <LspTextEdit>[
  for (final match in what.allMatches(text))
    LspTextEdit(
      range: LspRange(start: _positionOf(text, match.start), end: _positionOf(text, match.end)),
      newText: to,
    ),
];

/// The part of [text] that is between « and » in [marked] becomes [to].
LspTextEdit _one(String text, String marked, String to) {
  final start = text.indexOf(marked.replaceAll(RegExp('[«»]'), '')) + marked.indexOf('«');
  return LspTextEdit(
    range: LspRange(
      start: _positionOf(text, start),
      end: _positionOf(text, start + marked.indexOf('»') - marked.indexOf('«') - 1),
    ),
    newText: to,
  );
}

/// The slow and plain way to do what [withTextEdits] does: from the last edit to the first, on the
/// lines with their breaks.
String _naive(String text, List<LspTextEdit> edits) {
  final lines = <String>[];
  var line = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    line.write(text[i]);
    if (text[i] == '\n' || (text[i] == '\r' && (i + 1 == text.length || text[i + 1] != '\n'))) {
      lines.add('$line');
      line = StringBuffer();
    }
  }
  lines.add('$line');
  int offsetOf(LspPosition position) =>
      lines.take(position.line).join().length + position.character;
  var result = text;
  for (final edit in edits.reversed) {
    result =
        result.substring(0, offsetOf(edit.range.start)) +
        edit.newText +
        result.substring(offsetOf(edit.range.end));
  }
  return result;
}

void main() {
  const root = '/p';
  const box = '$root/lib/box.dart';
  const crate = '$root/lib/crate.dart';
  const page = '$root/lib/page.dart';
  const other = '$root/lib/a/other.dart';
  const exports = '$root/lib/exports.dart';
  const outside = '/sdk/framework.dart';
  const boxText = "import 'page.dart';\n\nclass Box {\n  final int size = 1;\n}\n";
  const pageText = "import 'box.dart';\nfinal a = Box(), b = Box();\n";
  const otherText = "import 'package:p/box.dart';\r\nfinal c = Box();\n";
  const exportsText = "export 'box.dart';\n";

  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  void create(Map<String, String> onDisk) {
    files = MemoryCodeFilesRepository(files: onDisk);
    analysis = MemoryDartAnalysisRepository()
      ..onImportsFor = (from, to) => const DartProjectEdit(<String, List<LspTextEdit>>{});
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
    );
  }

  setUp(
    () => create(<String, String>{
      box: boxText,
      page: pageText,
      other: otherText,
      exports: exportsText,
      outside: 'class State {\n  void dispose() {}\n}\n',
    }),
  );
  tearDown(() => workspace.close());

  LspLocation place(String path, [String? marked]) => LspLocation(
    path: path,
    range: marked == null
        ? const LspRange(
            start: LspPosition(line: 0, character: 0),
            end: LspPosition(line: 0, character: 1),
          )
        : _one(files.files[path]!, marked, '').range,
  );

  /// What the server found for the rename of [from] to [to].
  CodeRenameFound found(
    String from,
    String to,
    Map<String, List<LspTextEdit>> edits, {
    ({String from, String to})? fileRename,
    LspLocation? declaration,
    bool Function()? isCurrent,
  }) => (
    oldName: from,
    newName: to,
    declaration: declaration ?? place(box),
    edit: DartProjectEdit(edits, fileRename: fileRename),
    isCurrent: isCurrent ?? () => true,
    diskChanges: 0,
  );

  /// The rename of `Box` to `Crate` everywhere, with its file unless [file] is false.
  CodeRenameFound boxToCrate({bool file = true, String to = crate}) =>
      found('Box', 'Crate', <String, List<LspTextEdit>>{
        page: _all(pageText, 'Box', 'Crate'),
        box: _all(boxText, 'Box', 'Crate'),
        other: _all(otherText, 'Box', 'Crate'),
      }, fileRename: file ? (from: box, to: to) : null);

  /// The imports of [box], for [boxToCrate].
  DartProjectEdit importsOfBox() => DartProjectEdit(<String, List<LspTextEdit>>{
    page: _all(pageText, "'box.dart'", "'crate.dart'"),
    other: _all(otherText, "'package:p/box.dart'", "'package:p/crate.dart'"),
    exports: _all(exportsText, "'box.dart'", "'crate.dart'"),
  });

  /// The plan for one edit of [text], a file of its own.
  Future<RenamePlan?> planOne(String text, String marked, String from, String to) {
    const path = '$root/lib/one.dart';
    files.put(path, text, notify: false);
    return workspace.planRename(
      found(from, 'x', <String, List<LspTextEdit>>{
        path: <LspTextEdit>[_one(text, marked, to)],
      }),
      caretPath: path,
    );
  }

  Map<String, String> textsOf(ProjectChange change) => <String, String>{
    for (final step in change.files) step.to: step.after,
  };

  group('there is no plan', () {
    const new_ = '$root/lib/new.dart';

    test('when a Dart file changed after the search', () async {
      files.put(new_, 'final d = Box();\n');
      await pumpEventQueue();
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
    });

    test('when one changed while the imports were asked for', () async {
      analysis.onImportsFor = (from, to) async {
        files.put(new_, "import 'box.dart';\n");
        await pumpEventQueue();
        return importsOfBox();
      };
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
    });

    test('but there is one when another file changed', () async {
      files.put('$root/README.md', 'x');
      await pumpEventQueue();
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNotNull);
    });
  });

  group('the files', () {
    test('are counted, that of the caret first and the others by path', () async {
      final plan = (await workspace.planRename(boxToCrate(file: false), caretPath: page))!;

      expect((plan.oldName, plan.newName), ('Box', 'Crate'));
      expect(plan.files, <Object>[
        (path: page, places: 2),
        (path: other, places: 1),
        (path: box, places: 1),
      ]);
      expect((plan.overrides, plan.generated), (false, 0));
      expect((plan.fileRename, plan.obstacle), (null, null));
    });

    test('without an edit are left out', () async {
      final plan = await workspace.planRename(
        found('Box', 'Crate', <String, List<LspTextEdit>>{
          page: const <LspTextEdit>[],
          box: _all(boxText, 'Box', 'Crate'),
        }),
        caretPath: box,
      );

      expect(plan!.files, <Object>[(path: box, places: 1)]);
      expect(plan.change(renameFile: false).files, hasLength(1));
    });

    test('made by a generator are counted', () async {
      const generated = '$root/lib/box.g.dart';
      const inFolder = '$root/lib/generated/box.dart';
      files
        ..put(generated, 'Box a;\n', notify: false)
        ..put(inFolder, 'Box a;\n', notify: false);

      final plan = await workspace.planRename(
        found('Box', 'Crate', <String, List<LspTextEdit>>{
          for (final path in <String>[generated, inFolder]) path: _all('Box a;\n', 'Box', 'Crate'),
          box: _all(boxText, 'Box', 'Crate'),
        }),
        caretPath: box,
      );

      expect(plan!.generated, 2);
    });

    test('are not generated because of a folder above the project', () async {
      const path = '/generated/app/lib/box.dart';
      final inFolder = CodeWorkspace(
        projectId: 2,
        root: '/generated/app',
        files: files..put(path, boxText, notify: false),
        state: MemoryCodeViewStateRepository(),
        analysis: MemoryDartAnalysisRepository(),
      );
      addTearDown(inFolder.close);

      final plan = await inFolder.planRename(
        found('Box', 'Crate', <String, List<LspTextEdit>>{path: _all(boxText, 'Box', 'Crate')}),
        caretPath: path,
      );

      expect(plan!.generated, 0);
    });
  });

  group('an edit fits', () {
    for (final (text, marked, from, to) in <(String, String, String, String)>[
      ('Box a;', '«Box» a', 'Box', 'Crate'),
      ('A(repo: 1);', '«repo»:', '_repo', 'store'),
      ('final _repo = 1;', '«_repo»', '_repo', '_store'),
      ('final _repo = 1;', '«_repo»', 'repo', '_store'),
      ('class _PageState {}', '«_PageState»', 'Page', '_ScreenState'),
      ('Box.named();', 'Box«.named»', 'named', '.other'),
      ('Box(:final title)', '(«»:final', 'title', 'title'),
      ('m.Text a;', '«m.»Text', 'm', 'mat.'),
      ("import 'a.dart' as m;", "'«» as m", 'm', ''),
      ('final _ = 1;', '«_»', '_', 'a'),
    ]) {
      test('that makes $marked of $from', () async {
        final plan = await planOne(text, marked, from, to);
        expect(
          plan!.change(renameFile: false).files.single.after,
          _naive(text, <LspTextEdit>[_one(text, marked, to)]),
        );
      });
    }

    for (final (text, marked, from) in <(String, String, String)>[
      ('Bag a;', '«Bag» a', 'Box'),
      ('box a;', '«box» a', 'Box'),
      ('final a = 1;', '«a»', '_'),
      ("import 'box.dart';", "«'box.dart'»", 'Box'),
    ]) {
      test('but not that makes $marked of $from', () async {
        expect(await planOne(text, marked, from, 'x'), isNull);
      });
    }
  });

  group('there is no plan', () {
    test('when one place of many does not fit', () async {
      files.put(other, otherText.replaceAll('Box', 'Bag'), notify: false);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
    });

    test('when a place is past the end of its line or of the file', () async {
      for (final (line, start, end) in <(int, int, int)>[(2, 6, 99), (2, 98, 99), (99, 0, 3)]) {
        final edit = LspTextEdit(
          range: LspRange(
            start: LspPosition(line: line, character: start),
            end: LspPosition(line: line, character: end),
          ),
          newText: 'Crate',
        );
        final plan = await workspace.planRename(
          found('Box', 'Crate', <String, List<LspTextEdit>>{
            box: <LspTextEdit>[edit],
          }),
          caretPath: box,
        );
        expect(plan, isNull, reason: '$line:$start-$end');
      }
    });

    test('when a range ends before it starts', () async {
      const edit = LspTextEdit(
        range: LspRange(
          start: LspPosition(line: 2, character: 9),
          end: LspPosition(line: 2, character: 6),
        ),
        newText: 'Crate',
      );
      final plan = await workspace.planRename(
        found('Box', 'Crate', const <String, List<LspTextEdit>>{
          box: <LspTextEdit>[edit],
        }),
        caretPath: box,
      );
      expect(plan, isNull);
    });

    test('when edits overlap, but there is when they only touch', () async {
      const text = 'Box.Box a;';
      Future<RenamePlan?> planOf(String first, String second) {
        files.put(page, text, notify: false);
        return workspace.planRename(
          found('Box', 'x', <String, List<LspTextEdit>>{
            page: <LspTextEdit>[_one(text, second, 'b'), _one(text, first, 'a')],
          }),
          caretPath: page,
        );
      }

      expect(await planOf('«Box.»Box', 'Box«.Box»'), isNull);
      expect(await planOf('«Box»', '«Box»'), isNull);
      final plan = (await planOf('«Box.»Box', '.«Box» a'))!;
      expect(plan.change(renameFile: false).files.single.after, 'ab a;');
    });

    test('when a file is outside the project, by its path or by a link', () async {
      Future<RenamePlan?> planOf(String path) => workspace.planRename(
        found('dispose', 'free', <String, List<LspTextEdit>>{
          path: _all(files.files[path]!, 'dispose', 'free'),
        }),
        caretPath: box,
      );

      expect(await planOf(outside), isNull);
      files
        ..put('$root/linked/a.dart', 'dispose();', notify: false)
        ..links['$root/linked'] = '/elsewhere';
      expect(await planOf('$root/linked/a.dart'), isNull);
    });

    test('when the file would leave the project', () async {
      expect(
        await workspace.planRename(boxToCrate(to: '/elsewhere/crate.dart'), caretPath: box),
        isNull,
      );
    });

    test('when a file is gone, not text any more or too large', () async {
      files.notText.add(other);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
      files.notText.clear();
      files.tooLarge.add(other);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
      files.tooLarge.clear();
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNotNull);
      files.remove(other, notify: false);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
    });

    test('when an import does not fit or its file is gone', () async {
      analysis.onImportsFor = (from, to) => importsOfBox();
      files.put(exports, "export 'bag.dart';\n", notify: false);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
      // The end is that of the name, but it is another file.
      files.put(exports, "//xport 'mybox.dart'", notify: false);
      analysis.onImportsFor = (from, to) => DartProjectEdit(<String, List<LspTextEdit>>{
        exports: _all("//xport 'mybox.dart'", "'mybox.dart'", "'crate.dart'"),
      });
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
      files.remove(exports, notify: false);
      expect(await workspace.planRename(boxToCrate(), caretPath: page), isNull);
    });

    test('when the code changed while the files were read', () async {
      var current = true;
      files.onRead = (path) async => current = false;
      final stale = found('Box', 'Crate', <String, List<LspTextEdit>>{
        box: _all(boxText, 'Box', 'Crate'),
      }, isCurrent: () => current);

      expect(await workspace.planRename(stale, caretPath: box), isNull);
    });
  });

  group('the warning', () {
    const leaf = '$root/lib/leaf.dart';
    const base = '$root/lib/base.dart';
    const text = 'class A {\n  void dispose() {}\n}\n';

    /// The plan to rename `dispose`, which is declared in [leaf], a file of its own.
    Future<bool> warned({String name = 'dispose'}) async {
      final plan = (await workspace.planRename(
        found(name, 'free', <String, List<LspTextEdit>>{
          leaf: _all(text, name, 'free'),
        }, declaration: place(leaf, '«$name»')),
        caretPath: leaf,
      ))!;
      expect(plan.isOverrideUnknown, isFalse);
      expect(plan.superUse, isNull);
      return plan.overrides;
    }

    /// The same when it cannot be told: no warning of an override, but the list.
    Future<void> expectUnknown() async {
      final plan = (await workspace.planRename(
        found('dispose', 'free', <String, List<LspTextEdit>>{
          leaf: _all(text, 'dispose', 'free'),
        }, declaration: place(leaf, '«dispose»')),
        caretPath: leaf,
      ))!;
      expect(
        (plan.isOverrideUnknown, plan.overrides, plan.superUse, plan.needsList),
        (true, false, null, true),
      );
    }

    /// The server's answers: what the member in the first file overrides, by path.
    void overriding(Map<String, LspLocation> above) =>
        analysis.onOverridden = (path, position) => above[path];

    setUp(() {
      files
        ..put(leaf, text, notify: false)
        ..put(base, text, notify: false);
    });

    test('is there for a method from outside, over two steps in the project', () async {
      final asked = <(String, LspPosition)>[];
      analysis.onOverridden = (path, position) {
        asked.add((path, position));
        return path == leaf ? place(base, '«dispose»') : place(outside, '«dispose»');
      };

      expect(await warned(), isTrue);
      const at = LspPosition(line: 1, character: 7);
      expect(asked, <Object>[(leaf, at), (base, at)]);
    });

    test('is not there when nothing is overridden', () async {
      expect(await warned(), isFalse);
    });

    test('is not there when the chain ends in the project', () async {
      overriding(<String, LspLocation>{leaf: place(base, '«dispose»')});
      expect(await warned(), isFalse);
    });

    test('is not there for a class, whose superclass has another name', () async {
      overriding(<String, LspLocation>{leaf: place(outside, '«State»')});
      expect(await warned(name: 'A'), isFalse);
    });

    test(
      'is not there for a class or its constructor, whatever its superclass is called',
      () async {
        const card = 'class State extends s.State {\n  const State();\n}\nfinal a = State();\n';
        files.put(leaf, card, notify: false);
        analysis.onOverridden = (path, position) => place(outside, '«State»');
        // Where a use of the class leads: to the class, or to the constructor.
        for (final declaration in <String>['class «State»', 'const «State»']) {
          final plan = await workspace.planRename(
            found('State', 'Kart', <String, List<LspTextEdit>>{
              leaf: _all(card, RegExp(r'(?<!\.)State'), 'Kart'),
            }, declaration: place(leaf, declaration)),
            caretPath: leaf,
          );
          expect(plan!.overrides, isFalse, reason: declaration);
        }
      },
    );

    test('is not there for a named constructor, but for a method of that name', () async {
      const error = 'class E extends A {\n  E.dispose() : super.dispose();\n}\n';
      files.put(leaf, error, notify: false);
      analysis.onOverridden = (path, position) => place(outside, '«dispose»');
      Future<bool> warnedFor(LspTextEdit edit) async => (await workspace.planRename(
        found('dispose', 'free', <String, List<LspTextEdit>>{
          leaf: <LspTextEdit>[edit],
        }, declaration: place(leaf, 'E.«dispose»')),
        caretPath: leaf,
      ))!.overrides;

      expect(await warnedFor(_one(error, 'E«.dispose»', '.free')), isFalse);
      expect(await warnedFor(_one(error, 'E.«dispose»', 'free')), isTrue);
    });

    test('is not known when the server fails, at once or after a step in the project', () async {
      analysis.overriddenFails = true;
      await expectUnknown();
      analysis
        ..overriddenFails = false
        ..onOverridden = (path, position) {
          if (path == base) analysis.overriddenFails = true;
          return place(base, '«dispose»');
        };
      await expectUnknown();
    });

    test('is not known when the file outside cannot be read or is shorter', () async {
      overriding(<String, LspLocation>{leaf: place(outside, '«dispose»')});
      files.put(outside, '', notify: false);
      await expectUnknown();
      files.remove(outside, notify: false);
      await expectUnknown();
    });

    test('is not asked for of a class: nothing can fail then', () async {
      analysis.overriddenFails = true;
      final plan = await workspace.planRename(boxToCrate(file: false), caretPath: page);
      expect((plan!.overrides, plan.isOverrideUnknown), (false, false));
    });

    test('knows a folder linked into the project as outside', () async {
      files
        ..put('$root/.fvm/sdk/a.dart', text, notify: false)
        ..links['$root/.fvm/sdk'] = '/sdk';
      overriding(<String, LspLocation>{leaf: place('$root/.fvm/sdk/a.dart', '«dispose»')});
      expect(await warned(), isTrue);
    });

    group('says what a use of `super` becomes', () {
      const mixed = '$root/lib/mixed.dart';

      /// The use in the warning when `dispose` becomes `free` in [text], a file that is not open.
      Future<Object?> useIn(String code, {bool isOutside = true}) async {
        files.put(mixed, code, notify: false);
        analysis.onOverridden = (path, position) => isOutside ? place(outside, '«dispose»') : null;
        final plan = await workspace.planRename(
          found('dispose', 'free', <String, List<LspTextEdit>>{
            leaf: _all(text, 'dispose', 'free'),
            mixed: _all(code, RegExp(r'\bdispose\b'), 'free'),
          }, declaration: place(leaf, '«dispose»')),
          caretPath: leaf,
        );
        expect(plan!.overrides, isOutside);
        return plan.superUse;
      }

      const call = (before: 'dispose()', after: 'free()');
      const other = (before: 'dispose', after: 'free');
      for (final (code, use) in const <(String, Object?)>[
        ('class B extends A {\n  end() { super.dispose(); }\n}\n', call),
        ('class B extends A {\r\n  end() => super . dispose ();\r\n}\r\n', call),
        ('class B extends A {\n  end() => super.dispose<int, List<A?>>();\n}\n', call),
        ('class B extends A {\n  end() => "\${super.dispose()}";\n}\n', call),
        ('class B extends A {\n  end() { super.dispose = 1; }\n}\n', other),
        ('class B extends A {\n  end() => f(super.dispose);\n}\n', other),
        ('class B extends A {\n  end() => super.dispose < 1;\n}\n', other),
        // A call says more than a use without one before it.
        ('class B extends A {\n  a() => super.dispose;\n  b() => super.dispose();\n}\n', call),
        ('class B extends A {\n  end() { dispose(); this.dispose(); a.dispose(); }\n}\n', null),
        ('class B extends A {\n  end() { \$super.dispose(); mysuper.dispose(); }\n}\n', null),
        // It is renamed with the parameter it stands for.
        ('class B extends A {\n  B({super.dispose});\n}\n', null),
        ('class B extends A {\r  B({super.dispose});\r}\r', null),
        ('class B extends A {\r\n\r\n  B({\r\n    super.dispose,\r\n  });\r\n}\r\n', null),
      ]) {
        test('in ${code.split('\n').skip(1).join(' ').trim()}: $use', () async {
          expect(await useIn(code), use);
        });
      }

      test('not without the warning, and not of another name in the edits', () async {
        const code = 'class B extends A {\n  end() => super.dispose();\n}\n';
        expect(await useIn(code, isOutside: false), isNull);

        files.put(mixed, 'class B {\n  end() => super.\$dispose();\n}\n', notify: false);
        analysis.onOverridden = (path, position) => place(outside, '«dispose»');
        final plan = await workspace.planRename(
          found('dispose', 'free', <String, List<LspTextEdit>>{
            leaf: _all(text, 'dispose', 'free'),
            mixed: _all(files.files[mixed]!, r'$dispose', r'$free'),
          }, declaration: place(leaf, '«dispose»')),
          caretPath: leaf,
        );
        expect((plan!.overrides, plan.superUse), (true, null));
      });
    });

    test('gives up after ten steps', () async {
      var steps = 0;
      analysis.onOverridden = (path, position) {
        steps++;
        return place(base, '«dispose»');
      };
      await expectUnknown();
      expect(steps, 10);
    });
  });

  group("the file's name", () {
    test('is offered with the imports, which are asked for once', () async {
      final asked = <(String, String)>[];
      analysis.onImportsFor = (from, to) {
        asked.add((from, to));
        // A file without an edit is not part of the change.
        return DartProjectEdit(<String, List<LspTextEdit>>{
          ...importsOfBox().files,
          outside: const <LspTextEdit>[],
        });
      };

      final plan = (await workspace.planRename(boxToCrate(), caretPath: page))!;

      expect(plan.fileRename, (from: box, to: crate));
      expect(plan.obstacle, isNull);
      // The places are those of the name.
      expect(plan.files, <Object>[
        (path: page, places: 2),
        (path: other, places: 1),
        (path: box, places: 1),
      ]);
      expect(plan.change(renameFile: true).files.map((step) => (step.from, step.to)), <Object>[
        (page, page),
        (other, other),
        (box, crate),
        (exports, exports),
      ]);
      expect(textsOf(plan.change(renameFile: true)), <String, String>{
        page: "import 'crate.dart';\nfinal a = Crate(), b = Crate();\n",
        other: "import 'package:p/crate.dart';\r\nfinal c = Crate();\n",
        crate: "import 'page.dart';\n\nclass Crate {\n  final int size = 1;\n}\n",
        exports: "export 'crate.dart';\n",
      });
      expect(textsOf(plan.change(renameFile: false)), <String, String>{
        page: "import 'box.dart';\nfinal a = Crate(), b = Crate();\n",
        other: "import 'package:p/box.dart';\r\nfinal c = Crate();\n",
        box: "import 'page.dart';\n\nclass Crate {\n  final int size = 1;\n}\n",
      });
      expect(asked, <Object>[(box, crate)]);
    });

    test('and the change can be applied and undone', () async {
      analysis.onImportsFor = (from, to) => importsOfBox();
      final before = Map<String, String>.of(files.files);
      final plan = (await workspace.planRename(boxToCrate(), caretPath: page))!;

      final change = plan.change(renameFile: true);
      expect((await workspace.changes.apply(change)).refusal, isNull);
      expect(files.files.keys, isNot(contains(box)));
      expect(files.files[exports], "export 'crate.dart';\n");
      expect((await workspace.changes.undo(change)).refusal, isNull);
      expect(files.files, before);
    });

    test('is not offered when the server stopped after the rename was found', () async {
      // Without a server it answers `null`.
      analysis.onImportsFor = null;

      final plan = (await workspace.planRename(boxToCrate(), caretPath: page))!;

      expect(plan.obstacle, FileRenameObstacle.unknown);
      expect(plan.fileRename, (from: box, to: crate));
      expect(textsOf(plan.change(renameFile: true)).keys, <String>[page, other, box]);
    });

    Future<RenamePlan> refused(FileRenameObstacle obstacle) async {
      analysis.onImportsFor = (from, to) => fail('asked for the imports');
      final plan = (await workspace.planRename(boxToCrate(), caretPath: page))!;
      expect(plan.obstacle, obstacle);
      expect(plan.fileRename, (from: box, to: crate));
      expect(plan.change(renameFile: true).files.map((step) => step.to), <String>[
        page,
        other,
        box,
      ]);
      return plan;
    }

    test('is not offered when it is taken', () async {
      files.put(crate, '', notify: false);
      await refused(FileRenameObstacle.exists);
    });

    test('is not offered while a tab has the text of a deleted file of that name', () async {
      files.put(crate, 'x', notify: false);
      await workspace.tabs.open(crate);
      files.remove(crate, notify: false);
      await refused(FileRenameObstacle.exists);
    });

    test('is not taken by the file itself in another letter case', () async {
      const upper = '$root/lib/Box.dart';
      // As a disk that ignores letter case answers.
      files
        ..put(upper, boxText, notify: false)
        ..links[upper] = box;

      final plan = await workspace.planRename(boxToCrate(to: upper), caretPath: page);

      expect((plan!.fileRename, plan.obstacle), ((from: box, to: upper), null));
    });

    test('is not offered while the file has unsaved edits, but is with only a fold', () async {
      final document = await workspace.tabs.open(box);
      document.editing.collapseChunk(2, 4);
      expect(document.unsaved, isFalse);
      expect((await workspace.planRename(boxToCrate(), caretPath: page))!.obstacle, isNull);

      document.editing
        ..selection = const CodeLineSelection.collapsed(index: 1, offset: 0)
        ..replaceSelection('//');
      await refused(FileRenameObstacle.unsaved);
    });

    for (final (part, isOne) in <(String, bool)>[
      ("part 'box.g.dart';", true),
      ('part "src/box.freezed.dart";', true),
      ("  part  'box.g.dart';", true),
      ("part 'boxes.dart';", false),
      ("part 'my_box.g.dart';", false),
      ("part of 'box.g.dart';", false),
      ("// part 'box.g.dart';", false),
      ("import 'box.g.dart';", false),
    ]) {
      test('${isOne ? 'is not' : 'is'} offered for a file with $part', () async {
        // After the class, so that the edits stay in their places.
        files.put(box, '$boxText$part\n', notify: false);
        if (isOne) {
          await refused(FileRenameObstacle.parts);
        } else {
          final plan = await workspace.planRename(boxToCrate(), caretPath: page);
          expect(plan!.obstacle, isNull);
        }
      });
    }
  });

  group('the list is needed', () {
    Future<bool> needed(CodeRenameFound found, {String caretPath = box}) async =>
        (await workspace.planRename(found, caretPath: caretPath))!.needsList;

    CodeRenameFound inBox({({String from, String to})? fileRename}) => found(
      'Box',
      'Crate',
      <String, List<LspTextEdit>>{box: _all(boxText, 'Box', 'Crate')},
      fileRename: fileRename,
    );

    test('not for a name that is in the open file only', () async {
      expect(await needed(inBox()), isFalse);
    });

    test('for another file, also when it is the only one', () async {
      expect(await needed(boxToCrate(file: false)), isTrue);
      // `_repo` to `repo`, asked at `repo:` in another file.
      expect(await needed(inBox(), caretPath: page), isTrue);
    });

    test("for the file's name, and for what is against it", () async {
      final withFile = inBox(fileRename: (from: box, to: crate));
      expect(await needed(withFile), isTrue);
      files.put(crate, '', notify: false);
      expect(await needed(withFile), isTrue);
    });

    test('for a class of one file whose imports are not known', () async {
      analysis.onImportsFor = (from, to) => null;
      expect(await needed(inBox(fileRename: (from: box, to: crate))), isTrue);
    });

    test('for the warning', () async {
      files.put(outside, 'size', notify: false);
      analysis.onOverridden = (path, position) => place(outside, '«size»');
      final overriding = found('size', 'width', <String, List<LspTextEdit>>{
        box: _all(boxText, 'size', 'width'),
      }, declaration: place(box, '«size»'));
      expect(await needed(overriding), isTrue);
      analysis.overriddenFails = true;
      expect(await needed(overriding), isTrue);
    });
  });

  group('an open file', () {
    test('is planned with the text of its tab and the line break it is saved with', () async {
      const mixed = 'Box a;\r\nBox b;\r\nBox c;\n';
      files.put(page, mixed, notify: false);
      final document = await workspace.tabs.open(page);
      document.editing
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 0)
        ..replaceSelection('// ');
      final text = document.editing.text;
      expect(text, '// Box a;\r\nBox b;\r\nBox c;\r\n');

      final plan = await workspace.planRename(
        found('Box', 'Crate', <String, List<LspTextEdit>>{page: _all(text, 'Box', 'Crate')}),
        caretPath: page,
      );

      final step = plan!.change(renameFile: false).files.single;
      expect(step.before, text);
      expect(step.after, '// Crate a;\r\nCrate b;\r\nCrate c;\r\n');
    });
  });

  test('a workspace without an analysis has no plan', () async {
    final without = CodeWorkspace(
      projectId: 2,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
    );
    addTearDown(without.close);
    expect(await without.planRename(boxToCrate(), caretPath: page), isNull);
  });

  group('withTextEdits', () {
    LspTextEdit edit(int line, int start, int end, String text, {int? endLine}) => LspTextEdit(
      range: LspRange(
        start: LspPosition(line: line, character: start),
        end: LspPosition(line: endLine ?? line, character: end),
      ),
      newText: text,
    );

    test('leaves every line break as it is', () {
      expect(
        withTextEdits('a1\r\na2\ra3\na4\r\n\r\na6', <LspTextEdit>[
          edit(5, 0, 1, 'F'),
          edit(1, 0, 1, 'BB'),
          edit(2, 1, 2, ''),
          edit(3, 0, 1, 'D'),
        ]),
        'a1\r\nBB2\ra\nD4\r\n\r\nF6',
      );
    });

    test('takes an edit at the end, with and without a line break there', () {
      expect(withTextEdits('a\nb', <LspTextEdit>[edit(1, 1, 1, '!')]), 'a\nb!');
      expect(withTextEdits('a\nb\n', <LspTextEdit>[edit(2, 0, 0, '!')]), 'a\nb\n!');
      expect(withTextEdits('', <LspTextEdit>[edit(0, 0, 0, '!')]), '!');
    });

    test('takes a place past the end of its line or of the text for that end', () {
      expect(withTextEdits('ab\r\nc', <LspTextEdit>[edit(0, 1, 9, 'X')]), 'aX\r\nc');
      expect(withTextEdits('ab', <LspTextEdit>[edit(7, 0, 3, '!')]), 'ab!');
    });

    test('puts inserts at one place in their order, before a replacement there', () {
      expect(
        withTextEdits('abc', <LspTextEdit>[
          edit(0, 1, 2, 'X'),
          edit(0, 1, 1, '1'),
          edit(0, 1, 1, '2'),
        ]),
        'a12Xc',
      );
    });

    test('counts an emoji before the place as two', () {
      expect(withTextEdits("'🐶' Box", <LspTextEdit>[edit(0, 5, 8, 'Crate')]), "'🐶' Crate");
    });

    test('takes an edit over several lines', () {
      expect(withTextEdits('ab\r\ncd\ref', <LspTextEdit>[edit(0, 1, 1, '-', endLine: 2)]), 'a-f');
    });

    test('without edits gives the text', () {
      expect(withTextEdits('a\r\nb', const <LspTextEdit>[]), 'a\r\nb');
    });

    test('does the same as the plain way on random texts', () {
      final random = Random(20261224);
      const pieces = <String>['a', 'Box', ' ', '\n', '\r\n', '\r', '🐶', 'é', ''];
      String some(int most) => <String>[
        for (var i = random.nextInt(most); i > 0; i--) pieces[random.nextInt(pieces.length)],
      ].join();
      for (var run = 0; run < 2000; run++) {
        final text = some(30);
        // Between `\r` and `\n` there is no place.
        final places = <int>[
          for (var i = 0; i <= text.length; i++)
            if (i == 0 || i == text.length || text.substring(i - 1, i + 1) != '\r\n') i,
        ];
        final cuts = <int>[
          for (var i = 2 * random.nextInt(4); i > 0; i--) places[random.nextInt(places.length)],
        ]..sort();
        final edits = <LspTextEdit>[
          for (var i = 0; i < cuts.length; i += 2)
            LspTextEdit(
              range: LspRange(
                start: _positionOf(text, cuts[i]),
                end: _positionOf(text, cuts[i + 1]),
              ),
              newText: some(4),
            ),
        ];
        expect(withTextEdits(text, edits), _naive(text, edits), reason: '$text $edits');
      }
    });
  });
}
