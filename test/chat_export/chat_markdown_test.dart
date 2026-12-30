import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat_export/models/chat_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String markdown(List<ChatItem> items, {String title = 'Cart'}) => chatMarkdown(
    items,
    title: title,
    user: 'You',
    agent: 'Claude Code',
    projectRoot: '/Users/ann/shop',
    home: '/Users/ann',
  );

  ToolCallItem call(
    int seq,
    String title, {
    String? path,
    String? kind,
    String? parent,
    String status = 'completed',
  }) => ToolCallItem(
    seq,
    toolCallId: 't$seq',
    title: title,
    kind: kind,
    status: status,
    locations: <String>[?path],
    parentToolCallId: parent,
    rawOutput: 'the output',
  );

  test('messages of both sides under headings, calls between them as lines', () {
    expect(
      markdown(<ChatItem>[
        const UserMessageItem(1, text: 'Fix the cart\n'),
        const AgentThoughtItem(2, text: 'hmm'),
        const AgentMessageItem(3, text: 'I look at it.'),
        call(
          4,
          'Read /Users/ann/shop/lib/cart.dart',
          kind: 'read',
          path: '/Users/ann/shop/lib/cart.dart',
        ),
        call(5, 'flutter test\n--no-pub', kind: 'execute', status: 'failed'),
        const AgentMessageItem(6, text: 'Done:\n\n- one\n- two'),
        const TurnEndItem(7, stopReason: 'end_turn'),
        const UserMessageItem(8, text: 'Thanks'),
      ]),
      '''
# Cart

## You

Fix the cart

## Claude Code

I look at it.

- Read `lib/cart.dart`
- `flutter test …` ✗

Done:

- one
- two

## You

Thanks
''',
    );
  });

  test('what a subagent did stands under its call', () {
    expect(
      markdown(<ChatItem>[
        call(1, 'Look around'),
        call(2, 'Read a.dart', kind: 'read', path: '/Users/ann/shop/a.dart', parent: 't1'),
        call(3, 'Read b.dart', kind: 'read', path: '/Users/ann/shop/b.dart', parent: 't1'),
      ]),
      '# Cart\n\n## Claude Code\n\n- Look around\n  - Read `a.dart`\n  - Read `b.dart`\n',
    );
  });

  test('the plan with ticks', () {
    expect(
      markdown(<ChatItem>[
        const PlanItem(
          1,
          entries: <PlanEntry>[
            PlanEntry(content: 'Look', status: 'completed'),
            PlanEntry(content: 'Fix', status: 'in_progress'),
          ],
        ),
      ]),
      '# Cart\n\n## Claude Code\n\n- [x] Look\n- [ ] Fix\n',
    );
  });

  test('the home folder and its name stay here', () {
    final text = markdown(<ChatItem>[
      const AgentMessageItem(
        1,
        text:
            'See /Users/ann/shop/lib/a.dart, /Users/ann/shop, /Users/ann/shop2/b and '
            '/Users/ann/.zshrc; file:///Users/ann/shop/c. Not /Users/anna.',
      ),
    ]);
    expect(text, contains('See lib/a.dart, ., ~/shop2/b and ~/.zshrc; file://c. Not /Users/anna.'));
  });

  test('nor does it in the name of a folder made of its path', () {
    final text = markdown(<ChatItem>[
      const AgentMessageItem(
        1,
        text: 'Read /Users/ann/.claude/projects/-Users-ann-shop/memory/MEMORY.md and -Users-anna.',
      ),
    ]);
    expect(text, contains('Read ~/.claude/projects/~-shop/memory/MEMORY.md and -Users-anna.'));
  });

  test('a longer path that has a folder in it stays a path', () {
    final text = markdown(<ChatItem>[
      const AgentMessageItem(1, text: 'See /Users/ann/shop.bak/x and /backup/Users/ann/shop/y.'),
    ]);
    expect(text, contains('See ~/shop.bak/x and /backup/~/shop/y.'));
  });

  test('images of a message are told of', () {
    expect(
      markdown(<ChatItem>[
        const UserMessageItem(
          1,
          text: 'Look',
          images: <MessageImage>[MessageImage(mimeType: 'image/png', data: 'aGk=')],
        ),
      ]),
      '# Cart\n\n## You\n\nLook\n\n*[image/png]*\n',
    );
  });

  test('a question with its answer, a secret one without', () {
    String ask({required bool isSecret}) => markdown(<ChatItem>[
      QuestionItem(
        1,
        requestId: 'r',
        form: QuestionForm(
          message: 'Which one?',
          fields: <QuestionField>[
            QuestionTextField(
              key: 'shop',
              title: 'Shop',
              question: null,
              required: true,
              secret: isSecret,
            ),
            const QuestionChoiceField(
              key: 'place',
              title: null,
              question: 'Where?',
              required: true,
              secret: false,
              options: <QuestionOption>[QuestionOption(value: 'n', title: 'North')],
              multiple: true,
              noteKey: null,
            ),
          ],
        ),
        state: QuestionState.answered,
        answers: const <String, Object?>{
          'shop': 'Avera',
          'place': <Object?>['n'],
        },
      ),
    ]);
    expect(
      ask(isSecret: false),
      '# Cart\n\n## Claude Code\n\n> Which one?\n>\n> - Shop: Avera\n> - Where?: North\n',
    );
    expect(ask(isSecret: true), isNot(contains('Avera')));
  });

  test('a file name of any title', () {
    expect(markdownFileName('Fix: cart/menu?'), 'Fix cart menu.md');
    expect(markdownFileName('  '), 'chat.md');
    expect(markdownFileName('.hidden'), 'hidden.md');
    expect(markdownFileName('/Users/ann/x fix', home: '/Users/ann'), '~ x fix.md');
    expect(markdownFileName('я' * 200).length, lessThan(90));
  });
}
