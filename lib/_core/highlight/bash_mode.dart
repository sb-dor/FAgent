import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/re_highlight.dart';

/// The words of the shell that stand where a command does.
const String _words =
    'if|then|else|elif|fi|for|while|until|in|do|done|case|esac|function|select|true|false';

/// The name or the path of a command, not the `NAME` of `NAME=value`.
const String _command = r'[A-Za-z_.~/][\w./~+-]*(?![\w./~+=-])';

/// The highlight rules of the shell: the ones of `re_highlight`, and the name of a command and its
/// options, which those leave plain.
final Mode bashMode = langBash.copyWith(
  Mode(
    contains: <Mode>[
      ...langBash.contains as List<Mode>,
      // At the beginning of a line or after `&&`, `||`, `|`, `;` and `$(`.
      Mode(scope: 'title', begin: '(?<=(?:^|[;|&(])[ \\t]*)(?!(?:$_words)(?![\\w./~+-]))$_command'),
      Mode(scope: 'keyword', begin: r'(?<=\s)--?[A-Za-z][\w-]*'),
    ],
  ),
);
