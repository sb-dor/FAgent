import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_code_agent/project_copy/widgets/project_copy_chip.dart';
import 'package:flutter_code_agent/project_copy/widgets/project_copy_note.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<List<bool>> pump(WidgetTester tester, ChatPlace place, {bool locked = false}) async {
    useDesktopView(tester);
    final chosen = <bool>[];
    await tester.pumpWidget(
      testApp(
        Center(
          child: ProjectCopyChip(place: place, locked: locked, onChanged: chosen.add),
        ),
      ),
    );
    return chosen;
  }

  testWidgets('offers a copy, and says what stays in the project', (tester) async {
    final chosen = await pump(tester, const ChatPlace(branch: 'main', uncommitted: 3));

    await tester.tap(find.text('In the project'));
    await tester.pumpAndSettle();
    expect(
      find.text('A branch from main, in another folder\n3 uncommitted files stay in the project'),
      findsOneWidget,
    );
    await tester.tap(find.text('In its own copy'));
    await tester.pumpAndSettle();

    expect(chosen, <bool>[true]);
  });

  testWidgets('goes back to the project', (tester) async {
    final chosen = await pump(tester, const ChatPlace(isCopy: true, branch: 'flarness/chat-1'));

    await tester.tap(find.text('In its own copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In the project'));
    await tester.pumpAndSettle();

    expect(chosen, <bool>[false]);
  });

  for (final (reason, text) in <(NoCopyReason, String)>[
    (NoCopyReason.noGit, 'The project is not in a git repository'),
    (NoCopyReason.noCommit, 'The project has no commit yet'),
  ]) {
    testWidgets('$reason: the copy is grey and says why', (tester) async {
      final chosen = await pump(tester, ChatPlace(noCopy: reason));

      await tester.tap(find.text('In the project'));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      await tester.tap(find.text('In its own copy'));
      await tester.pumpAndSettle();

      expect(chosen, isEmpty);
    });
  }

  testWidgets('while the copy is made there is no menu', (tester) async {
    await pump(tester, const ChatPlace(work: CopyWork.making));

    await tester.tap(find.text('Making the copy…'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('In its own copy'), findsNothing);
  });

  testWidgets('a chat that has started only shows its branch', (tester) async {
    await pump(tester, const ChatPlace(isCopy: true, branch: 'flarness/cart'), locked: true);
    await tester.tap(find.text('flarness/cart'));
    await tester.pumpAndSettle();
    expect(find.text('In the project'), findsNothing);

    await pump(tester, const ChatPlace(noCopy: NoCopyReason.noGit), locked: true);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('the note shows the output of pub get and can be closed', (tester) async {
    useDesktopView(tester);
    var closed = 0;
    await tester.pumpWidget(
      testApp(
        ProjectCopyNote(
          place: const ChatPlace(isCopy: true, warning: 'no version of foo'),
          onDismiss: () => closed++,
        ),
      ),
    );

    expect(find.text('The copy is ready, but `flutter pub get` failed in it'), findsOneWidget);
    expect(find.text('no version of foo'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    expect(closed, 1);
  });

  testWidgets('the note tells why there is no copy', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      testApp(
        ProjectCopyNote(
          place: const ChatPlace(error: NoCopyException(NoCopyReason.noCommit)),
          onDismiss: () {},
        ),
      ),
    );

    expect(find.text('The project has no commit yet'), findsOneWidget);
  });
}
