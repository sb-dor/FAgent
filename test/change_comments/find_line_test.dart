import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/change_comments/models/find_line.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const path = '/p/lib/cart.dart';

  ChangedFile file(List<(String?, String)> diffs) => ChangedFile(
    path: path,
    status: 'modified',
    diffs: <ToolDiffContent>[
      for (final (before, after) in diffs)
        ToolDiffContent(path: path, oldText: before, newText: after),
    ],
  );

  Future<LineFound> found(ChangedFile file, String code) async =>
      await findLine(file, code) as LineFound;

  test('one line of the new text', () async {
    final line = await found(file(const <(String?, String)>[('a\nb', 'a\nc')]), 'c');
    expect(line.place, placeIn(file(const <(String?, String)>[('a\nb', 'a\nc')]), 0, 2));
    expect(line.excerpt, const <DiffLine>[
      DiffLine(DiffLineKind.same, 'a'),
      DiffLine(DiffLineKind.removed, 'b'),
      DiffLine(DiffLineKind.added, 'c'),
    ]);
  });

  test('several lines stand for the last of them, over what was removed between', () async {
    final line = await found(file(const <(String?, String)>[('a\nb\nd', 'a\nc\nd')]), 'a\nc\nd\n');
    expect(line.excerpt.last, const DiffLine(DiffLineKind.same, 'd'));
  });

  test('a removed line', () async {
    final line = await found(file(const <(String?, String)>[('a\nb', 'a')]), 'b');
    expect(line.excerpt.last, const DiffLine(DiffLineKind.removed, 'b'));
  });

  test('the indentation may differ when nothing has the same one', () async {
    final line = await found(
      file(const <(String?, String)>[(null, 'f() {\n    go();\n}')]),
      'go();',
    );
    expect(line.place.line, 1);

    final exact = await found(file(const <(String?, String)>[(null, 'x\n  x')]), '  x');
    expect(exact.place.line, 1);
  });

  test(
    'the latest change that has it wins, and a repeated change is told from the first',
    () async {
      final twice = file(const <(String?, String)>[('a', 'b'), ('b', 'a'), ('a', 'b'), ('c', 'd')]);
      final line = await found(twice, 'b');
      expect(line.place, placeIn(twice, 2, 1));
      expect(line.place.repeat, 1);
    },
  );

  test('a changed line is meant rather than an equal one that was there', () async {
    final line = await found(file(const <(String?, String)>[('x;\ny;', 'x;\ny;\nx;')]), 'x;');
    expect(line.excerpt.last.kind, DiffLineKind.added);
  });

  test('says when it cannot tell which line is meant', () async {
    final two = file(const <(String?, String)>[(null, 'if (a) {\n}\nif (b) {\n}')]);
    expect(await findLine(two, '}'), isA<LineAmbiguous>().having((it) => it.count, 'count', 2));
    expect((await found(two, 'if (b) {\n}')).place.line, 3);
  });

  test('says when no change has it', () async {
    expect(await findLine(file(const <(String?, String)>[('a', 'b')]), 'z'), isA<LineNotFound>());
    expect(await findLine(file(const <(String?, String)>[]), 'z'), isA<LineNotFound>());
    expect(await findLine(file(const <(String?, String)>[('a', 'b')]), ' \n'), isA<LineNotFound>());
  });
}
