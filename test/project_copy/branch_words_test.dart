import 'package:flutter_code_agent/project_copy/data/branch_words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (message, words) in <(String, String?)>[
    ('Add a cart screen', 'add-a-cart-screen'),
    ('Экран корзины!', 'ekran-korziny'),
    ('Щётка и объём', 'shchetka-i-obem'),
    ('  fix: `login()` crash…  ', 'fix-login-crash'),
    ('Fix it\nThe second line is not a name', 'fix-it'),
    ('\n\nFix it', 'fix-it'),
    ('?!… ', null),
    ('修正', null),
    ('', null),
    ('Name.lock', 'name-lock'),
    ('../../etc', 'etc'),
    ('one two three four five six seven', 'one-two-three-four-five'),
  ]) {
    test('"$message" → $words', () => expect(branchWords(message), words));
  }

  test('a long word is cut', () {
    expect(branchWords('a' * 200)!.length, 40);
    expect(branchWords('${'a' * 38} bcdef'), 'a' * 38);
  });
}
