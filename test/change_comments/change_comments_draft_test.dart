import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lines = LineDiff.compute(null, 'one\ntwo\nthree');
  DiffPlace at(int line) => DiffPlace(path: '/p/a.dart', newText: 'one\ntwo\nthree', line: line);

  late ChangeCommentsDraft draft;
  late int notified;

  setUp(() {
    notified = 0;
    draft = ChangeCommentsDraft()..addListener(() => notified++);
  });
  tearDown(() => draft.dispose());

  test('a comment is added where the field was opened', () {
    draft.open(at(1), lines);
    expect(draft.opened, at(1));
    draft.field.text = '  Rename it ';
    draft.submit();

    expect(draft.opened, isNull);
    expect(draft.field.text, isEmpty);
    expect(draft.at(at(1))?.text, 'Rename it');
    expect(draft.at(at(1))?.excerpt, lines.take(2));
    expect(draft.countOf('/p/a.dart'), 1);
    expect(draft.countOf('/p/b.dart'), 0);
    expect(notified, greaterThan(0));
  });

  test('an empty comment is not added, an emptied one is deleted', () {
    draft
      ..open(at(0), lines)
      ..submit();
    expect(draft.comments, isEmpty);

    draft.open(at(0), lines);
    draft.field.text = 'x';
    draft
      ..submit()
      ..open(at(0), lines);
    expect(draft.field.text, 'x');
    draft.field.clear();
    draft.submit();
    expect(draft.comments, isEmpty);
  });

  test('closing the field keeps the comment there was', () {
    draft.open(at(0), lines);
    draft.field.text = 'x';
    draft
      ..submit()
      ..open(at(0), lines);
    draft.field.text = 'y';
    draft.close();

    expect(draft.opened, isNull);
    expect(draft.at(at(0))?.text, 'x');
  });

  test('opening another line keeps what was written', () {
    draft.open(at(0), lines);
    draft.field.text = 'first';
    draft.open(at(2), lines);

    expect(draft.at(at(0))?.text, 'first');
    expect(draft.opened, at(2));
    expect(draft.field.text, isEmpty);
  });

  test('take gives every comment, the one being written too, and starts over', () {
    draft.open(at(0), lines);
    draft.field.text = 'first';
    draft
      ..submit()
      ..open(at(2), lines);
    draft.field.text = 'last';

    expect(draft.take().map((comment) => comment.text), <String>['first', 'last']);
    expect(draft.comments, isEmpty);
    expect(draft.opened, isNull);
  });

  test('remove and clear', () {
    for (final line in <int>[0, 1, 2]) {
      draft.open(at(line), lines);
      draft.field.text = '$line';
    }
    draft
      ..submit()
      ..remove(at(1));
    expect(draft.comments.map((comment) => comment.text), <String>['0', '2']);
    draft.clear();
    expect(draft.comments, isEmpty);
  });

  test('each chat has its own', () {
    final drafts = ChangeCommentsDrafts();
    addTearDown(drafts.dispose);
    expect(drafts.of(1), same(drafts.of(1)));
    expect(drafts.of(1), isNot(same(drafts.of(2))));
  });

  group('a finding of the agent', () {
    ChangeComment finding(int line, String text) => ChangeComment(
      place: at(line),
      excerpt: excerptOf(lines, line),
      text: text,
      isOfAgent: true,
    );

    test('is a comment with its mark, until the user changes it', () {
      draft.addOfAgent(finding(1, 'Leaks'));
      expect(draft.at(at(1))?.text, 'Leaks');
      expect(draft.at(at(1))?.isOfAgent, isTrue);
      expect(notified, 1);

      draft
        ..open(at(1), lines)
        ..submit();
      expect(draft.at(at(1))?.isOfAgent, isTrue);

      draft.open(at(1), lines);
      draft.field.text = 'Leaks the timer';
      draft.submit();
      expect(draft.at(at(1))?.isOfAgent, isFalse);
    });

    test('is added to what the user has said about the line', () {
      draft.open(at(1), lines);
      draft.field.text = 'Mine';
      draft
        ..submit()
        ..addOfAgent(finding(1, 'Leaks'));
      expect(draft.at(at(1))?.text, 'Mine\nLeaks');
      expect(draft.at(at(1))?.isOfAgent, isFalse);
    });

    test('is there once when the agent says it again', () {
      draft
        ..addOfAgent(finding(1, 'Leaks'))
        ..addOfAgent(finding(1, 'Leaks'))
        ..addOfAgent(finding(1, 'And is slow'));
      expect(draft.comments.single.text, 'Leaks\nAnd is slow');
      expect(draft.comments.single.isOfAgent, isTrue);
    });

    test('does not get lost on the line that is being written', () {
      draft.open(at(1), lines);
      draft.field.text = 'Half a';
      draft.addOfAgent(finding(1, 'Leaks'));
      expect(draft.opened, at(1));
      draft.submit();
      expect(draft.at(at(1))?.text, 'Half a\nLeaks');
      expect(draft.at(at(1))?.isOfAgent, isFalse);
    });

    test('stays when the user leaves the line without a comment', () {
      draft
        ..open(at(1), lines)
        ..addOfAgent(finding(1, 'Leaks'))
        ..close();
      expect(draft.at(at(1))?.text, 'Leaks');
      expect(draft.at(at(1))?.isOfAgent, isTrue);
    });
  });
}
