import 'package:flutter_code_agent/prompt_history/models/earlier_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sent = <String>['Fix the login\nplease', 'run the tests', 'Tests of the LOGIN screen'];

  test('finds every word, in any order and case; the order stays', () {
    expect(searchMessages(sent, ''), sent);
    expect(searchMessages(sent, 'login '), <String>[sent[0], sent[2]]);
    expect(searchMessages(sent, 'login test'), <String>[sent[2]]);
    expect(searchMessages(sent, 'nothing'), isEmpty);
    expect(searchMessages(sent, '', limit: 2), hasLength(2));
  });

  test('a long message is shown from where the word is', () {
    expect(excerpt('Fix  the\n login', 'login'), 'Fix the login');
    final long = '${'word ' * 60}needle ${'more ' * 60}';
    final shown = excerpt(long, 'NEEDLE');
    expect(shown, startsWith('…'));
    expect(shown.indexOf('needle'), lessThan(40));
    expect(excerpt(long, ''), startsWith('word word'));
  });
}
