import 'package:flutter_code_agent/app_hands/data/app_call_describer.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/scripted_app_hands_repository.dart';

void main() {
  final hands = ScriptedAppHandsRepository(
    elements: const <UiElement>[
      UiElement(id: 'e1', kind: 'FilledButton', text: 'Pay', visible: true),
    ],
  );
  final describe = appCallDescriber(
    hands: hands,
    projectOf: (sessionId) async => sessionId == 10 ? 1 : null,
  );

  test('names the element the call is about', () async {
    expect(await describe(10, 'tap', <String, Object?>{'element': 'e1'}), 'Pay');
  });

  test('knows nothing of an unknown element, a point or a chat without a project', () async {
    expect(await describe(10, 'tap', <String, Object?>{'element': 'e2'}), isNull);
    expect(await describe(10, 'tap', <String, Object?>{'x': 1, 'y': 2}), isNull);
    expect(await describe(11, 'tap', <String, Object?>{'element': 'e1'}), isNull);
  });
}
