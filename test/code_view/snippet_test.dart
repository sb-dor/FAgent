import 'package:flutter/services.dart';
import 'package:flutter_code_agent/code_view/controller/snippet_session.dart';
import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

void main() {
  const stful =
      r'class ${1:MyWidget} extends StatefulWidget {'
      '\n'
      r'  const ${1:MyWidget}({super.key});'
      '\n'
      '}\n'
      '\n'
      r'class _${1:MyWidget}State extends State<${1:MyWidget}> {'
      '\n'
      r'  ${0:// body}'
      '\n'
      '}';

  group('parse', () {
    test(r'reads $1, ${1:name}, ${1|a,b|}, $0 and escapes', () {
      final snippet = Snippet.parse(r'a $1 ${2:name} ${3|x,y|} \$5 \} $0');

      expect(snippet.text, r'a  name x $5 } ');
      expect(snippet.stops.map((stop) => stop.index), <int>[1, 2, 3, 0]);
      expect(snippet.stops[0].offsets, <(int, int)>[(2, 2)]);
      expect(snippet.stops[1].offsets, <(int, int)>[(3, 7)]);
      expect(snippet.stops[2].offsets, <(int, int)>[(8, 9)]);
      expect(snippet.stops[3].offsets, <(int, int)>[(15, 15)]);
    });

    test('placeholders with the same index are one stop with mirrors', () {
      final snippet = Snippet.parse(stful);

      expect(snippet.stops.first.index, 1);
      expect(snippet.stops.first.offsets, hasLength(4));
      expect(snippet.text, contains('class _MyWidgetState extends State<MyWidget>'));
    });

    test('a snippet without stops ends at its end', () {
      final snippet = Snippet.parse('plain');

      expect(snippet.stops.single.index, 0);
      expect(snippet.stops.single.offsets, <(int, int)>[(5, 5)]);
    });

    test('indented adds the line indent after every newline and shifts the stops', () {
      final snippet = Snippet.parse('a\n\$1b').indented('  ');

      expect(snippet.text, 'a\n  b');
      expect(snippet.stops.first.offsets, <(int, int)>[(4, 4)]);
    });

    const card = <String, String>{'TM_FILENAME': 'user_card.dart', 'TM_FILENAME_BASE': 'user_card'};

    /// The stops by number, `$0` left out.
    Map<int, List<(int, int)>> stopsOf(Snippet snippet) => <int, List<(int, int)>>{
      for (final stop in snippet.stops)
        if (stop.index != 0) stop.index: stop.offsets,
    };

    test('a variable with a transform names the class after the file', () {
      final snippet = Snippet.parse(
        r'class ${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/} {}',
        variables: card,
      );

      expect(snippet.text, 'class UserCard {}');
      expect(stopsOf(snippet), isEmpty);
    });

    test('a stop can have a variable as its text', () {
      final snippet = Snippet.parse(
        r'${1:${TM_FILENAME_BASE/(.)(.*)/${1:/upcase}${2:/camelcase}/}}',
        variables: card,
      );

      expect(snippet.text, 'UserCard');
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 8)],
      });
    });

    test('a stop without text takes it from the first one of its number that has some', () {
      final snippet = Snippet.parse(r'const $1(); // ${1:Name}');

      expect(snippet.text, 'const Name(); // Name');
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(6, 10), (17, 21)],
      });
      expect(Snippet.parse(r'${1:$NOTHING} ${1:a} ${1:b}').text, 'a a a');
    });

    test('a stop inside a stop', () {
      final snippet = Snippet.parse(r'${2:${1:Foo}State}');

      expect(snippet.text, 'FooState');
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 3)],
        2: <(int, int)>[(0, 8)],
      });
    });

    test('a mirror has the stops inside too', () {
      final snippet = Snippet.parse(r'${2:${1:Foo}State} $2');

      expect(snippet.text, 'FooState FooState');
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 3), (9, 12)],
        2: <(int, int)>[(0, 8), (9, 17)],
      });
    });

    test('a stop inside a stop without any text is still a stop', () {
      expect(stopsOf(Snippet.parse(r'(${1:$2})')).keys, <int>[1, 2]);
    });

    test('a choice gives its first option and keeps them all', () {
      final snippet = Snippet.parse(r'A.${1|min,max|} $1');

      expect(snippet.text, 'A.min min');
      expect(snippet.stops.first.choices, <String>['min', 'max']);
      expect(snippet.stops.first.offsets, <(int, int)>[(2, 5), (6, 9)]);
      expect(snippet.stops.last.choices, isEmpty);
    });

    test('a comma, a bar and a backslash in an option are written with a backslash', () {
      expect(Snippet.parse(r'${1|a\,b,c|}').stops.first.choices, <String>['a,b', 'c']);
      expect(Snippet.parse(r'${1|a\|},\\|}').stops.first.choices, <String>['a|}', r'\']);
    });

    test('an unknown variable gives its default or nothing', () {
      expect(Snippet.parse(r'a${UNKNOWN:x}b').text, 'axb');
      expect(Snippet.parse(r'a$UNKNOWN b').text, 'a b');
      expect(Snippet.parse(r'a${UNKNOWN}b').text, 'ab');
      expect(Snippet.parse(r'${TM_FILENAME:x}', variables: card).text, 'user_card.dart');
      expect(stopsOf(Snippet.parse(r'${UNKNOWN:${1:x}}')), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 1)],
      });
    });

    test('a broken expression leaves the text', () {
      expect(Snippet.parse(r'${TM_FILENAME/(/x/}', variables: card).text, 'user_card.dart');
    });

    test('stops that hold themselves are empty, without an endless loop', () {
      expect(Snippet.parse(r'${1:$1}').text, '');
      expect(stopsOf(Snippet.parse(r'${1:$1}')), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 0)],
      });
      expect(Snippet.parse(r'${1:$2}${2:$1}').text, '');
    });

    test('a mirror with a transform shows the transformed text', () {
      final snippet = Snippet.parse(r'${1/(.*)/${1:/upcase}/} ${1:foo}');

      expect(snippet.text, 'FOO foo');
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(0, 3), (4, 7)],
      });
    });

    test(r'what only looks like a snippet stays: ${(a)}, ${a.b}, a lone $', () {
      const body = r'${(watch..stop()).elapsed} ${a.b} ${1/x} $ $';

      expect(Snippet.parse(body).text, body);
    });

    test(r'\$, \} and \\ are literal in a stop too', () {
      expect(Snippet.parse(r'${1:\$a\}\\} \$1').text, r'$a}\ $1');
    });

    test('deep nesting costs no more than its depth', () {
      String nested(String innermost) =>
          <int>[for (var index = 40; index > 0; index--) index]
              .fold(innermost, (body, index) => '\${$index:$body}');

      expect(Snippet.parse(nested('x')).stops, hasLength(41));
      expect(Snippet.parse(nested('x')).stops.first.offsets, <(int, int)>[(0, 1)]);
      expect(Snippet.parse(nested('')).stops, hasLength(41));
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('indented keeps choices, transforms and nesting', () {
      final snippet = Snippet.parse('a\n\${2:\${1|b,c|}\nd} \${1/(.*)/\${1:/upcase}/}')
          .indented('  ');

      expect(snippet.text, 'a\n  b\n  d B');
      expect(snippet.stops.first.choices, <String>['b', 'c']);
      expect(stopsOf(snippet), <int, List<(int, int)>>{
        1: <(int, int)>[(4, 5), (10, 11)],
        2: <(int, int)>[(4, 9)],
      });
      final [outer, inner, mirror, _] = snippet.ranges;
      expect(inner.parent, same(outer));
      expect(mirror.parent, isNull);
      expect(mirror.transform?.apply('b'), 'B');
    });
  });

  group('session', () {
    late CodeLineEditingController editing;

    SnippetSession start(
      String body, {
      String text = '',
      int line = 0,
      int column = 0,
      String indent = '',
    }) {
      editing = CodeLineEditingController.fromText(text);
      final snippet = Snippet.parse(body).indented(indent);
      editing
        ..selection = CodeLineSelection.collapsed(index: line, offset: column)
        ..replaceSelection(snippet.text);
      return SnippetSession(editing, line: line, column: column, snippet: snippet);
    }

    test('the stful body selects the widget name first; typing renames the State class too', () {
      final session = start(stful);

      expect(editing.selectedText, 'MyWidget');
      editing.replaceSelection('Counter');
      session.onEdit();

      expect(editing.text, contains('class Counter extends StatefulWidget {'));
      expect(editing.text, contains('const Counter({super.key});'));
      expect(editing.text, contains('class _CounterState extends State<Counter> {'));
      expect(session.active, isTrue);
    });

    test('Tab goes 1 → 2 → 0 and then ends; ⇧Tab goes back', () {
      final session = start(r'${1:a} ${2:b} $0');

      expect(editing.selectedText, 'a');
      expect(session.next(), isTrue);
      expect(editing.selectedText, 'b');
      expect(session.previous(), isTrue);
      expect(editing.selectedText, 'a');
      expect(session.next(), isTrue);
      expect(session.next(), isTrue);
      expect(editing.selection, const CodeLineSelection.collapsed(index: 0, offset: 4));
      expect(session.active, isFalse);
      expect(session.next(), isFalse);
    });

    test(r'Tab to a $0 with a text selects the text and ends the session', () {
      final session = start(r'${1:a}: ${0:const Placeholder()},');

      editing.replaceSelection('child');
      session.onEdit();
      expect(session.next(), isTrue);

      expect(editing.text, 'child: const Placeholder(),');
      expect(editing.selectedText, 'const Placeholder()');
      expect(session.active, isFalse);
    });

    test('an edit before a later stop shifts it', () {
      final session = start(r'${1:a} ${2:b}');

      editing.replaceSelection('longer');
      session
        ..onEdit()
        ..next();

      expect(editing.selectedText, 'b');
    });

    test('the caret leaving the snippet ends it', () {
      final session = start(r'${1:a} ${2:b}', text: '\nafter');

      editing.selection = const CodeLineSelection.collapsed(index: 1, offset: 3);
      session.onEdit();

      expect(session.active, isFalse);
    });

    test('end stops it', () {
      final session = start(r'${1:a}')..end();

      expect(session.active, isFalse);
      expect(session.next(), isFalse);
    });

    /// One edit as the editor makes it: [text] in place of the selection, the caret after its first
    /// [caret] characters (inside a pair it closed itself), or after all of it.
    void put(SnippetSession session, String text, {int? caret}) {
      final selection = editing.selection;
      final line = editing.codeLines[selection.startIndex].text;
      editing.edit(
        TextEditingValue(
          text: line.replaceRange(selection.startOffset, selection.endOffset, text),
          selection: TextSelection.collapsed(
            offset: selection.startOffset + (caret ?? text.length),
          ),
        ),
      );
      session.onEdit();
    }

    /// Types [text] letter by letter, each merged into the undo step of the one before.
    void type(SnippetSession session, String text) {
      for (final letter in text.split('')) {
        put(session, letter);
      }
    }

    /// Selects [from]–[to] of the first line, as the mouse does.
    void select(SnippetSession session, int from, [int? to]) {
      editing.selection = CodeLineSelection(
        baseIndex: 0,
        baseOffset: from,
        extentIndex: 0,
        extentOffset: to ?? from,
      );
      session.onEdit();
    }

    void undo(SnippetSession session) {
      editing.undo();
      session.onEdit();
    }

    void redo(SnippetSession session) {
      editing.redo();
      session.onEdit();
    }

    CodeLineSelection caretAt(int offset) => CodeLineSelection.collapsed(index: 0, offset: offset);

    test('a mirror with a transform changes when Tab leaves the stop', () {
      final session = start(r'${1:foo} ${1/(.*)/${1:/upcase}/}');
      expect(editing.text, 'foo FOO');

      type(session, 'bar');
      expect(editing.text, 'bar FOO');

      session.next();
      expect(editing.text, 'bar BAR');
      expect(editing.selection, caretAt(7));
    });

    test('a mirror with a transform changes when ⇧Tab leaves the stop', () {
      final session = start(r'${1:a} ${2:foo} ${2/(.*)/${1:/upcase}/}')..next();

      type(session, 'bar');
      expect(session.previous(), isTrue);

      expect(editing.text, 'a bar BAR');
      expect(editing.selectedText, 'a');
    });

    test('⇧Tab at the first stop leaves nothing', () {
      final session = start(r'${1:foo} ${1/(.*)/${1:/upcase}/}');
      type(session, 'bar');

      expect(session.previous(), isFalse);

      expect(editing.text, 'bar FOO');
      expect(session.active, isTrue);
    });

    test('the caret goes to the range without a transform, even when it comes second', () {
      final session = start(r'${1/(.*)/${1:/upcase}/} ${1:foo} $2');

      expect(editing.text, 'FOO foo ');
      expect(editing.selection.startOffset, 4);
      expect(editing.selectedText, 'foo');

      type(session, 'quux');
      session.next();
      expect(editing.text, 'QUUX quux ');
      expect(editing.selection, caretAt(10));
    });

    test('a transformed mirror edited by hand is the user’s own', () {
      final session = start(r'${1:foo} ${1/(.*)/${1:/upcase}/} $2');
      editing.selection = caretAt(7);
      session.onEdit();

      type(session, '!');
      expect(editing.text, 'foo FOO! ');
      session.next();

      expect(editing.text, 'foo FOO! ');
      expect(editing.selection, caretAt(9));
    });

    test('typing in stop 1 inside stop 2 grows stop 2', () {
      final session = start(r'${2:${1:Foo}State}');
      expect(editing.selectedText, 'Foo');

      type(session, 'Bar');
      expect(editing.text, 'BarState');

      session.next();
      expect(editing.selectedText, 'BarState');
    });

    test('a letter equal to the one after the stop still belongs to the stop', () {
      final session = start(r'${2:${1:Foo}State}');

      type(session, 'BarS');
      expect(editing.text, 'BarSState');
      type(session, 'x');

      expect(editing.text, 'BarSxState');
      session.next();
      expect(editing.selectedText, 'BarSxState');
      session.previous();
      expect(editing.selectedText, 'BarSx');
    });

    test('typing in stop 1 reaches the mirrors of the stop around it', () {
      final session = start(r'${2:${1:Foo}State} $2 $1');
      type(session, 'Bar');

      expect(editing.text, 'BarState BarState Bar');

      session.next();
      expect(editing.selectedText, 'BarState');
      type(session, 'X');
      expect(editing.text, 'X X Bar');
    });

    test('typing inside stop 2 but beside stop 1 keeps stop 1', () {
      final session = start(r'${2:${1:Foo}State} $2')..next();
      editing.selection = caretAt(5);
      session.onEdit();

      type(session, '_');
      expect(editing.text, 'FooSt_ate FooSt_ate');

      expect(session.previous(), isTrue);
      type(session, 'Bar');
      expect(editing.text, 'BarSt_ate BarSt_ate');
    });

    test(r'typing over stop 2 drops the stop inside it and Tab goes on to $0', () {
      final session = start(r'${2:${1:Foo}State};$0')..next();
      expect(editing.selectedText, 'FooState');

      type(session, 'Bar');
      expect(editing.text, 'Bar;');
      expect(session.active, isTrue);
      expect(session.previous(), isFalse);

      expect(session.next(), isTrue);
      expect(editing.selection, caretAt(4));
      expect(session.active, isFalse);
    });

    test('Tab skips a stop that was typed over', () {
      final session = start(r'${1:a ${2:b}} ${3:c}');

      type(session, 'x');
      session.next();

      expect(editing.text, 'x c');
      expect(editing.selectedText, 'c');
    });

    test(r'Tab goes to the end of the snippet when $0 was typed over', () {
      final session = start(r'${1:a $0 b};');

      type(session, 'x');

      expect(session.next(), isTrue);
      expect(editing.selection, caretAt(2));
      expect(session.active, isFalse);
    });

    test(r'$1$2 side by side: typing in stop 1 does not grow stop 2', () {
      final session = start(r'$1$2');

      type(session, 'ab');
      session.next();
      expect(editing.selection, caretAt(2));
      type(session, 'cd');
      expect(editing.text, 'abcd');

      session.previous();
      expect(editing.selectedText, 'ab');
      session.next();
      expect(editing.selectedText, 'cd');
    });

    test('mirrors side by side', () {
      final session = start(r'$1$1 $1');

      type(session, 'ab');

      expect(editing.text, 'abab ab');
      expect(editing.selection, caretAt(2));
    });

    test('an indent added before the stop does not end the session', () {
      final session = start(r'foo ${1:a} ${2:b}');

      editing.applyIndent();
      session.onEdit();

      expect(session.active, isTrue);
      session.next();
      expect(editing.selectedText, 'b');
    });

    group('the edited range', () {
      test('typing the text of an inner stop over its outer stop drops the inner one', () {
        final session = start(r'${1:${2:T}} ${3:c}');

        type(session, 'Task');
        session.next();

        expect(editing.text, 'Task c');
        expect(editing.selectedText, 'c');
      });

      test('so does a paste that begins or ends with it', () {
        for (final (body, pasted) in <(String, String)>[
          (r'${2:${1:Foo}State} ${3:c}', 'FooBar'),
          (r'${2:my${1:Foo}} ${3:c}', 'aFoo'),
        ]) {
          final session = start(body)..next();
          put(session, pasted);

          expect(session.previous(), isFalse, reason: body);
          session.next();
          expect(editing.selectedText, 'c', reason: body);
        }
      });

      test('so does a paste of the very same text', () {
        final session = start(r'${2:${1:Foo}} ${3:c}')..next();

        editing.replaceSelection('Foo');
        session.onEdit();

        expect(session.previous(), isFalse);
        expect(session.active, isTrue);
      });

      test('a caret put at the end of the selection keeps the inner stop', () {
        final session = start(r'${2:${1:Foo}State} ${3:c}')..next();
        select(session, 8);

        expect(session.previous(), isTrue);

        expect(editing.selectedText, 'Foo');
      });

      test('→ at the end of a stop and a letter keep the stop inside', () {
        final session = start(r'${1:foo(${2:x})} ${3:c}');
        expect(editing.selectedText, 'foo(x)');
        select(session, 6);

        type(session, ';');
        session.next();

        expect(editing.text, 'foo(x); c');
        expect(editing.selectedText, 'x');
      });

      test('→ at the end of a selection across two stops and a letter keep the session', () {
        final session = start(r'${1:a} ${2:b}');
        select(session, 0, 3);
        select(session, 3);

        type(session, '!');

        expect(editing.text, 'a b!');
        expect(session.active, isTrue);
        session.next();
        expect(editing.selectedText, 'b!');
      });

      test('a pair closed right after the same closing character', () {
        final session = start(r'foo()$1 x $1 ${2:b}');

        put(session, '()', caret: 1);
        expect(editing.text, 'foo()() x () b');
        type(session, 'a');

        expect(editing.text, 'foo()(a) x (a) b');
        expect(editing.selection, caretAt(7));
        session
          ..next()
          ..previous();
        expect(editing.selectedText, '(a)');
      });

      test('a pair in a stop right after one that ends with the same character', () {
        final session = start(r'${1:a}$2 | $1');
        type(session, 'f(');
        type(session, ')');
        session.next();

        put(session, '()', caret: 1);
        expect(editing.text, 'f()() | f()');
        type(session, 'z');

        expect(editing.text, 'f()(z) | f()');
      });

      test('typing over the closing bracket moves the caret only', () {
        final session = start(r'$1 $1');
        put(session, '()', caret: 1);

        select(session, 2);
        type(session, ';');

        expect(editing.text, '(); ();');
      });

      test('Backspace, Delete and a pair deleted at once', () {
        final session = start(r'((${1:aa}a)) $1');
        select(session, 4);
        editing.deleteBackward();
        session.onEdit();
        expect(editing.text, '((aa)) a');

        select(session, 2);
        editing.deleteForward();
        session.onEdit();
        expect(editing.text, '((a)) ');

        put(session, '()', caret: 1);
        expect(editing.text, '((()a)) ()');
        editing.deleteBackward();
        session.onEdit();
        expect(editing.text, '((a)) ');
      });

      test('text an input method replaces', () {
        final session = start(r'${1:a}i $1 ${2:b}');
        void compose(String line, int end) {
          editing.edit(
            TextEditingValue(
              text: line,
              selection: TextSelection.collapsed(offset: end),
              composing: TextRange(start: 0, end: end),
            ),
          );
          session.onEdit();
        }

        compose('ni a b', 1);
        expect(editing.text, 'ni n b');
        compose('nii n b', 2);
        expect(editing.text, 'nii ni b');
        compose('你i ni b', 1);

        expect(editing.text, '你i 你 b');
        session.next();
        expect(editing.selectedText, 'b');
      });

      test('a mirror edited by hand whose own stop is gone belongs to the stop around it', () {
        final session = start(r'${3:x${2:${1/(.*)/${1:/upcase}/}bc}y} ${1:kk}')
          ..next()
          ..next();
        expect(editing.text, 'xKKbcy kk');
        select(session, 4, 6);
        put(session, '');
        session.previous();

        select(session, 2);
        put(session, '!');

        expect(editing.text, 'xK!Kb kk');
        expect(session.active, isTrue);
      });
    });

    test('a transform sees the transforms inside its stop already done', () {
      for (final body in <String>[
        r'${2/(.*)/${1:/upcase}/}|${2:${1:a}${1/(.*)/${1:/upcase}/}}|',
        // The outer mirror stands inside a stop itself.
        r'${3:${2/(.*)/${1:/upcase}/}}|${2:${1:a}${1/(.*)/${1:/upcase}/}}|',
      ]) {
        final session = start(body);
        type(session, 'bc');
        session.next();

        expect(editing.text, 'BCBC|bcBC|', reason: body);
      }
    });

    group('choices', () {
      test('are those of the active stop', () {
        final session = start(r'${1:a}.${2|min,max|}');
        expect(session.choices, isEmpty);
        expect(session.activeText, 'a');

        session.next();
        expect(session.choices, <String>['min', 'max']);
        expect(session.activeText, 'min');

        session.next();
        expect(session.choices, isEmpty);
        expect(session.activeText, isEmpty);
      });

      test('choose replaces the text and its mirrors and stays on the stop', () {
        final session = start(r'A.${1|min,max,center|} $1 ${1/(.*)/${1:/upcase}/} ${2:b}')
          ..choose('center');
        expect(editing.text, 'A.center center MIN b');
        expect(editing.selection, caretAt(8));
        expect(session.activeText, 'center');
        expect(session.active, isTrue);

        session.choose('max');
        expect(editing.text, 'A.max max MIN b');

        session.next();
        expect(editing.text, 'A.max max MAX b');
        expect(editing.selectedText, 'b');
      });

      test('choose after typing takes the typed text away', () {
        final session = start(r'A.${1|min,max|};');
        type(session, 'ma');

        session.choose('max');

        expect(editing.text, 'A.max;');
      });

      test('choosing the text that is there leaves nothing to undo', () {
        final session = start(r'A.${1|min,max|};')..choose('min');
        expect(editing.selection, caretAt(5));

        undo(session);

        expect(editing.text, '');
      });
    });

    group('undo', () {
      test('after Tab updated a transform, and after choose, gives whole earlier texts', () {
        var session = start(r'${1:foo} $1 ${1/(.*)/${1:/upcase}/} ${2:b}');
        type(session, 'bar');
        session.next();
        expect(editing.text, 'bar bar BAR b');

        undo(session);
        expect(editing.text, 'bar bar FOO b');
        expect(session.active, isTrue);
        undo(session);
        expect(editing.text, 'foo foo FOO b');
        undo(session);
        expect(editing.text, '');
        expect(session.active, isFalse);

        session = start(r'A.${1|min,max|} $1 $1')..choose('max');
        expect(editing.text, 'A.max max max');

        undo(session);
        expect(editing.text, 'A.min min min');
        undo(session);
        expect(editing.text, '');
      });

      test('the session goes on from the text undo gave', () {
        final session = start(r'${1:foo} $1 ${1/(.*)/${1:/upcase}/} ${2:b}');
        type(session, 'longer');
        session.next();
        undo(session);
        expect(session.activeText, 'longer');

        type(session, 's');
        expect(editing.text, 'longers longers FOO b');
        session.next();

        expect(editing.text, 'longers longers LONGERS b');
        expect(editing.selectedText, 'b');
      });

      test('redo gives the whole text back and the session its stops', () {
        final session = start(r'${1:foo} $1 ${2:b}');
        type(session, 'bar');

        undo(session);
        redo(session);
        expect(editing.text, 'bar bar b');

        session.next();
        expect(editing.selectedText, 'b');
      });

      test('a paste into a stop after an undo is one step with its mirrors', () {
        final session = start(r'${1:foo} $1');
        type(session, 'bar');
        undo(session);

        editing.replaceSelection('pasted');
        session.onEdit();
        expect(editing.text, 'pasted pasted');

        undo(session);
        expect(editing.text, 'foo foo');
      });
    });

    test(
      'in an indented snippet a transform sees the text without the indent and gets it back',
      () {
        final session = start(
          '\${1:a\nb} \${1/(.*)\\n(.*)/\$2\n\$1/}\n\${2:c}',
          text: '  ',
          column: 2,
          indent: '  ',
        );
        expect(editing.text, '  a\n  b b\n  a\n  c');

        session.next();
        expect(editing.text, '  a\n  b b\n  a\n  c');
        expect(editing.selectedText, 'c');

        session.previous();
        editing.replaceSelection('x\n  y');
        session
          ..onEdit()
          ..next();
        expect(editing.text, '  x\n  y y\n  x\n  c');
      },
    );
  });
}
