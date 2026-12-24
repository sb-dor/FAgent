import 'package:flutter_code_agent/code_view/controller/code_creation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool created(String line) {
    final start = line.indexOf('Dog');
    return isCreation(
      line,
      start: start,
      end: start + 'Dog'.length,
      constructors: const <String>{'named'},
    );
  }

  for (final line in const <String>[
    "final d = Dog('a');",
    'final b = Dog<Map<String, List<int>>>(1);',
    "return Dog.named('a');",
    'items.map(Dog.named)',
    'f = Dog.new;',
    'run(Dog(',
    // The closing bracket is the one of the call, not one inside it or in a string.
    "run(Dog(')', f(1)), () => 1);",
    r"final d = Dog('it\'s) => ');",
    'final b = Dog<int>.named(1);',
    'final showcase = Dog(1);',
    'final d = Dog(1).whenDone();',
    'if (a == Dog(1) || b) {',
    'if (a != Dog(1) || b) {',
    'if (a == p.Dog(1) || b) {',
    'if (Dog(1) == a) {',
    'final d = Dog(1); // the first',
  ]) {
    test('created: $line', () => expect(created(line), isTrue));
  }

  for (final line in const <String>[
    "Dog.read('a')",
    'final Dog d;',
    '<Dog>[]',
    '/// Uses [Dog].',
    'class Cat extends Dog {',
    'if (x case Dog(age: 1))',
    'Dog(:final name) => name,',
    'Dog() when old => 1,',
    'Dog() || Cat() => 1,',
    'Dog<int>(age: f(1)) => 1,',
    "Dog(name: ')') => 1,",
    'Dog.namedBefore(1)',
    r'Dog.named$2(1)',
    'final Dog(:name) = dog;',
    'for (final Dog(:name) in dogs) {',
    'case p.Dog(age: 1):',
    '/// Like [Dog.named].',
    '// Dog(1)',
    'final Dog<int',
    'Dog',
  ]) {
    test('not created: $line', () => expect(created(line), isFalse));
  }
}
