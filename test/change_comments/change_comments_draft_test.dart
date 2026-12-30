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
}
