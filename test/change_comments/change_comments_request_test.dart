import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/models/change_comments_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ChangeComment comment(String path, String before, String after, int line, String text) =>
      ChangeComment(
        place: DiffPlace(path: path, oldText: before, newText: after, line: line),
        excerpt: excerptOf(LineDiff.compute(before, after), line),
        text: text,
      );

  test('a comment goes with its file and the lines that lead to its line', () {
    final request = changeCommentsRequest(<ChangeComment>[
      comment('/p/lib/a.dart', 'a\nb\nc\nd\ne', 'a\nb\nc\nd\nx', 5, 'Why x?'),
    ], projectRoot: '/p');

    expect(request, '''
Comments on your changes. Each is about the last line of the piece of the diff above it.

`lib/a.dart`
```diff
 c
 d
-e
+x
```
Why x?''');
  });

  test('the comments of a file stand under one heading, a file outside keeps its path', () {
    final request = changeCommentsRequest(<ChangeComment>[
      comment('/p/a.dart', '', 'one\ntwo', 0, 'First'),
      comment('/else/b.dart', '', 'three', 0, 'Other'),
      comment('/p/a.dart', '', 'one\ntwo', 1, 'Second'),
    ], projectRoot: '/p');

    expect('`a.dart`'.allMatches(request), hasLength(1));
    expect(request, contains('`/else/b.dart`'));
    expect(request.indexOf('Second'), lessThan(request.indexOf('Other')));
  });

  test('a path of any letters is one piece of code', () {
    final request = changeCommentsRequest(<ChangeComment>[
      comment('/p/a`b\nc.dart', '', 'one', 0, 'First'),
    ], projectRoot: '/p');
    expect(request, contains('\n\n``a`b c.dart``\n'));
  });

  test('code with fences of its own does not end the block', () {
    final request = changeCommentsRequest(<ChangeComment>[
      comment('/p/README.md', '', '````dart\nmain();', 1, 'Shorter'),
    ], projectRoot: '/p');

    expect(request, contains('`````diff\n+````dart\n+main();\n`````\nShorter'));
  });
}
