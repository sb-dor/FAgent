import 'package:flutter_code_agent/app_hands/models/app_screen.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _item(Map<String, Object?> fields) => <String, Object?>{
  'x': 10.4,
  'y': 20.6,
  'width': 88.0,
  'height': 40,
  'visible': true,
  ...fields,
};

String _line(Map<String, Object?> fields, {String? id = 'e1'}) =>
    UiElement.fromJson(_item(fields), id: id).forAgent();

void main() {
  group('UiElement.forAgent', () {
    test('a button', () {
      expect(
        _line(<String, Object?>{'kind': 'FilledButton', 'text': 'Add', 'key': 'add'}),
        'e1 FilledButton "Add" key=add at 10,21 88x40',
      );
    });

    test('a text has no id', () {
      expect(_line(<String, Object?>{'text': 'Count 0'}, id: null), '- "Count 0" at 10,21 88x40');
    });

    test('a field shows its value, also an empty one', () {
      expect(
        _line(<String, Object?>{'kind': 'TextField', 'text': 'Name', 'value': ''}),
        'e1 TextField "Name" value="" at 10,21 88x40',
      );
    });

    test('a hidden field shows its length only', () {
      expect(
        _line(<String, Object?>{'kind': 'TextField', 'text': 'Password', 'hiddenLength': 6}),
        'e1 TextField "Password" value hidden (6 characters) at 10,21 88x40',
      );
    });

    test('states', () {
      expect(
        _line(<String, Object?>{'kind': 'Switch', 'text': '', 'checked': false}),
        'e1 Switch off at 10,21 88x40',
      );
      expect(
        _line(<String, Object?>{'kind': 'ListTile', 'text': 'A', 'selected': true}),
        'e1 ListTile "A" selected at 10,21 88x40',
      );
      expect(
        _line(<String, Object?>{'kind': 'TextField', 'text': '', 'value': 'x', 'readOnly': true}),
        'e1 TextField value="x" read-only at 10,21 88x40',
      );
    });

    test('an element outside the window has no place', () {
      expect(
        UiElement.fromJson(const <String, Object?>{
          'kind': 'FilledButton',
          'text': 'Pay',
          'visible': false,
        }, id: 'e2').forAgent(),
        'e2 FilledButton "Pay" off screen',
      );
    });

    test('an element under something else is covered', () {
      expect(
        _line(<String, Object?>{'kind': 'FilledButton', 'text': 'Pay', 'visible': false}),
        'e1 FilledButton "Pay" covered at 10,21 88x40',
      );
    });

    test('line breaks are escaped and long texts cut', () {
      expect(_line(<String, Object?>{'text': 'a\nb'}, id: null), startsWith(r'- "a\nb" at'));
      expect(
        _line(<String, Object?>{'text': 'x' * 500}, id: null),
        startsWith('- "${'x' * UiElement.textLimit}…" at'),
      );
    });
  });

  group('AppScreen', () {
    UiElement at(String text, double x, double y) => UiElement.fromJson(<String, Object?>{
      'text': text,
      'x': x,
      'y': y,
      'width': 5,
      'height': 5,
      'visible': true,
    });

    test('goes from top to bottom, then from left to right', () {
      final screen = AppScreen(
        width: 800,
        height: 600,
        elements: <UiElement>[at('c', 0, 50), at('b', 90, 11), at('a', 10, 12)],
      );

      expect(screen.elements.map((e) => e.text), <String>['a', 'b', 'c']);
    });

    test('says how many elements it leaves out', () {
      final screen = AppScreen(
        width: 800,
        height: 600,
        elements: <UiElement>[for (var i = 0; i < AppScreen.limit + 3; i++) at('$i', 0, i * 20)],
      );

      expect(screen.elements, hasLength(AppScreen.limit));
      expect(screen.forAgent(), startsWith('Screen 800x600'));
      expect(screen.forAgent(), endsWith('3 more are left out.'));
    });

    test('an empty screen', () {
      final screen = AppScreen(width: 800, height: 600, elements: const <UiElement>[]);

      expect(screen.forAgent(), contains('Nothing'));
    });
  });
}
