import 'package:flutter_code_agent/chat/models/app_action.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _meta(
  String tool,
  Map<String, Object?> arguments, {
  Object? target,
}) => <String, Object?>{
  'flutter_code_agent': <String, Object?>{'tool': tool, 'arguments': arguments, 'target': ?target},
};

void main() {
  test('takes the words of the app before the name the agent used', () {
    expect(
      AppAction.parse(_meta('tap', <String, Object?>{'element': 'e1'}, target: 'Pay')),
      const AppAction(tool: 'tap', target: 'Pay'),
    );
    expect(
      AppAction.parse(_meta('tap', <String, Object?>{'element': 'e1'})),
      const AppAction(tool: 'tap', target: 'e1'),
    );
    expect(
      AppAction.parse(_meta('tap', <String, Object?>{'x': 10, 'y': 20})),
      const AppAction(tool: 'tap', point: '10,20'),
    );
    expect(
      AppAction.parse(_meta('tap', <String, Object?>{'x': 10.4, 'y': 20}, target: 'Pay')),
      const AppAction(tool: 'tap', point: '10.4,20', target: 'Pay'),
    );
  });

  test('reads typing and scrolling', () {
    expect(
      AppAction.parse(
        _meta('enter_text', <String, Object?>{'element': 'e2', 'text': 'Ann', 'submit': true}),
      ),
      const AppAction(tool: 'enter_text', target: 'e2', text: 'Ann', submit: true),
    );
    expect(
      AppAction.parse(_meta('scroll', <String, Object?>{'direction': 'up', 'until': 'Top'})),
      const AppAction(tool: 'scroll', direction: 'up', until: 'Top'),
    );
  });

  test('has nothing the tool ignores: the agent could put its own words on the card', () {
    const extra = <String, Object?>{
      'element': 'e1',
      'text': 'Only opens a preview',
      'submit': true,
      'until': 'x',
      'direction': 'down',
    };
    expect(
      AppAction.parse(_meta('tap', extra, target: 'Pay')),
      const AppAction(tool: 'tap', target: 'Pay'),
    );
    expect(
      AppAction.parse(_meta('scroll', extra)),
      const AppAction(tool: 'scroll', target: 'e1', direction: 'down', until: 'x'),
    );
    expect(
      AppAction.parse(_meta('enter_text', extra)),
      const AppAction(tool: 'enter_text', target: 'e1', text: 'Only opens a preview', submit: true),
    );
  });

  test('is not made of anything else', () {
    expect(AppAction.parse(null), isNull);
    expect(AppAction.parse(<String, Object?>{'other': 1}), isNull);
    expect(AppAction.parse(_meta('hot_reload', const <String, Object?>{})), isNull);
    expect(
      AppAction.parse(<String, Object?>{
        'flutter_code_agent': <String, Object?>{'tool': 'tap'},
      }),
      isNull,
    );
  });

  test('has a short form', () {
    expect(const AppAction(tool: 'tap', target: 'Pay').summary, 'tap "Pay"');
    expect(const AppAction(tool: 'tap', point: '1,2', target: 'Pay').summary, 'tap 1,2 ("Pay")');
    expect(
      const AppAction(tool: 'scroll', direction: 'down', until: 'Item 9').summary,
      'scroll down "Item 9"',
    );
  });
}
