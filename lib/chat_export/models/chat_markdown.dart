import 'package:characters/characters.dart';
import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/tool_row_label.dart';

/// The chat [items] as a page of Markdown to read or to send: the [title], the messages under the
/// headings [user] and [agent], a line for each tool call, the plan and the questions. Thoughts,
/// the output of tools and diffs are left out.
///
/// Paths inside [projectRoot] become relative to it and the [home] folder becomes `~`, so the name
/// of the user does not leave with the text.
String chatMarkdown(
  List<ChatItem> items, {
  required String title,
  required String user,
  required String agent,
  required String projectRoot,
  String? home,
}) {
  final page = _Page(projectRoot)..heading('# $title');
  for (final entry in groupFeed(items)) {
    if (entry case SingleEntry(item: final UserMessageItem message)) {
      page
        ..speaker(user)
        ..block(message.text)
        ..block(message.images.map((image) => '*[${image.mimeType}]*').join(' '));
    } else {
      page.agentEntry(entry, agent);
    }
  }
  return _withoutFolders(page.toString(), projectRoot: projectRoot, home: home);
}

/// [title] as the name of a Markdown file, without the name of the user when it names a folder in
/// their [home].
String markdownFileName(String title, {String? home}) {
  final name = _withoutHome(title, home)
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[\s.]+'), '')
      .trim();
  return '${name.isEmpty ? 'chat' : name.characters.take(80).toString().trim()}.md';
}

String _withoutFolders(String text, {required String projectRoot, String? home}) {
  // Not a part of a longer path or name: `/work/shop` in `/old/work/shop`, `/work/shop2` and
  // `/work/shop.bak`.
  final root = '(?<![\\w.-])${RegExp.escape(projectRoot)}';
  final relative = text
      .replaceAll(RegExp('$root/'), '')
      .replaceAll(RegExp('$root(?![\\w-]|\\.\\w)'), '.');
  return _withoutHome(relative, home);
}

/// [text] with `~` for the [home] folder. Also where it is a part of a longer path, or of a name made
/// of a path with dashes, as Claude Code names its folders: it has the name of the user.
String _withoutHome(String text, String? home) {
  if (home == null || home.length < 2) return text;
  final folder = RegExp.escape(home);
  final dashed = RegExp.escape(home.replaceAll(RegExp('[^A-Za-z0-9]'), '-'));
  return text
      .replaceAll(RegExp('(?<![\\w.-])$folder(?![\\w-])'), '~')
      .replaceAll(RegExp('$folder(?![\\w-])'), '/~')
      .replaceAll(RegExp('$dashed(?![A-Za-z0-9])'), '~');
}

/// Puts the parts of the page together, with a blank line between them.
final class _Page {
  _Page(this._root);

  final String _root;
  final StringBuffer _text = StringBuffer();
  String? _speaker;

  /// The last part is a list, which the next line goes on with.
  bool _inList = false;

  void heading(String line) => block(line);

  void speaker(String name) {
    if (_speaker == name) return;
    _speaker = name;
    block('## $name');
  }

  void block(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_text.isNotEmpty) _text.writeln();
    _text.writeln(trimmed);
    _inList = false;
  }

  void _line(String text, int depth) {
    if (!_inList && _text.isNotEmpty) _text.writeln();
    _text.writeln('${'  ' * depth}- $text');
    _inList = true;
  }

  void agentEntry(FeedEntry entry, String agent, {int depth = 0}) {
    switch (entry) {
      case SingleEntry(:final item):
        _agentItem(item, agent, depth);
      case ReadGroupEntry(:final calls):
        for (final call in calls) {
          _agentItem(call, agent, depth);
        }
      case SubagentEntry(:final call, :final entries):
        _agentItem(call, agent, depth);
        for (final entry in entries) {
          agentEntry(entry, agent, depth: depth + 1);
        }
      case StepsEntry(:final entries):
        for (final entry in entries) {
          agentEntry(entry, agent, depth: depth);
        }
    }
  }

  void _agentItem(ChatItem item, String agent, int depth) {
    switch (item) {
      case AgentMessageItem(:final text):
        speaker(agent);
        block(text);
      case final ToolCallItem call:
        speaker(agent);
        _line(_callText(call), depth);
      case PlanItem(:final entries):
        speaker(agent);
        // A list of its own.
        _inList = false;
        for (final entry in entries) {
          _line('[${entry.status == 'completed' ? 'x' : ' '}] ${_oneLine(entry.content)}', 0);
        }
        _inList = false;
      case QuestionItem(:final form, :final answers):
        speaker(agent);
        _question(form, answers);
      case _:
        break;
    }
  }

  String _callText(ToolCallItem call) {
    final label = toolRowLabel(
      title: call.title,
      path: call.locations.firstOrNull,
      projectRoot: _root,
    );
    final title = _oneLine(label.title ?? '');
    final path = label.name == null ? null : '`${label.folder ?? ''}${label.name}`';
    return <String>[
      // The title of a command is the command.
      if (title.isNotEmpty && call.kind == 'execute') '`$title`' else if (title.isNotEmpty) title,
      ?path,
      if (call.status == 'failed') '✗',
    ].join(' ');
  }

  void _question(QuestionForm form, Map<String, Object?> answers) {
    final lines = <String>[
      ...form.message.trim().split('\n'),
      '',
      for (final field in form.fields)
        if (!field.secret && answers[field.key] != null)
          '- ${field.title ?? field.question ?? field.key}: ${_answer(field, answers)}',
    ];
    block(lines.map((line) => line.isEmpty ? '>' : '> $line').join('\n').replaceFirst(_tail, ''));
  }

  static final RegExp _tail = RegExp(r'(\n>)+$');

  static String _answer(QuestionField field, Map<String, Object?> answers) {
    final answer = answers[field.key];
    final values = answer is List<Object?> ? answer : <Object?>[answer];
    final titles = <String, String>{
      if (field is QuestionChoiceField)
        for (final option in field.options) option.value: option.title,
    };
    return values.map((value) => titles['$value'] ?? _oneLine('$value')).join(', ');
  }

  /// The first line of [text]; `…` says that there was more.
  static String _oneLine(String text) {
    final lines = text.trim().split('\n');
    return lines.length == 1 ? lines.single : '${lines.first.trimRight()} …';
  }

  @override
  String toString() => _text.toString();
}
