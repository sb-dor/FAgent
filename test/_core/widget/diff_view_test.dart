import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/span_color.dart';
import '../../support/test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, String path, String? before, String after) =>
      tester.pumpWidget(
        testApp(
          DiffView(
            path: path,
            oldText: before,
            newText: after,
            lines: LineDiff.compute(before, after),
          ),
        ),
      );

  testWidgets('the changed code is colored by the language of the file', (tester) async {
    await pump(tester, '/p/lib/a.dart', 'final a = 1;\nreturn;', 'final a = load();\nreturn;');

    expect(spanColorOf(tester, 'load'), AppColors.light.syntaxFunction);
    expect(spanColorOf(tester, '1'), AppColors.light.syntaxNumber);
    expect(spanColorOf(tester, 'return'), AppColors.light.syntaxControl);
    // Brackets and signs are as bright as in the editor.
    expect(spanColorOf(tester, '();'), AppColors.light.text);
    expect(find.text('-final a = 1;'), findsOneWidget);
    expect(find.text('+final a = load();'), findsOneWidget);
    expect(find.text(' return;'), findsOneWidget);
  });

  testWidgets('each side is highlighted as its own code', (tester) async {
    // The old side opens a comment the new one does not have.
    await pump(tester, '/p/a.dart', '/*\nfinal a;\n*/', 'final a;');

    expect(find.text(' final a;'), findsOneWidget);
    expect(spanColorOf(tester, 'final'), AppColors.light.syntaxKeyword);
    expect(spanColorOf(tester, '/*'), AppColors.light.syntaxComment);
  });

  testWidgets('new lines take their colors, an unknown file stays plain', (tester) async {
    await pump(tester, '/p/a.dart', null, 'final a;');
    await pump(tester, '/p/a.dart', null, 'await b;');
    expect(spanColorOf(tester, 'await'), AppColors.light.syntaxControl);

    await pump(tester, '/p/NOTES', null, 'await b;');
    expect(find.text('+await b;'), findsOneWidget);
    expect(spanColorOf(tester, 'await'), isNull);
  });
}
