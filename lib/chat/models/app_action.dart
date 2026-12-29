import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';

/// What the agent wants to do in the running app, for the permission card.
///
/// The app writes it into the request itself (`describedAppCall`), so its words are not the agent's.
@immutable
final class AppAction {
  /// Creates an action.
  const AppAction({
    required this.tool,
    this.target,
    this.point,
    this.text,
    this.submit = false,
    this.direction,
    this.until,
  });

  /// Reads the `_meta` of a permission request; `null` when the request is about something else.
  static AppAction? parse(Object? meta) {
    if (meta
        case {
          appMcpServerName: {
            'tool': final String tool,
            'arguments': final Map<Object?, Object?> arguments,
          },
        }
        when appMcpActingTools.contains(tool)) {
      final known = (meta[appMcpServerName]! as Map<Object?, Object?>)['target'];
      final (x, y, element) = (arguments['x'], arguments['y'], arguments['element']);
      // The agent's own word counts only when it has the form of a name of the list.
      final target = known is String && known.isNotEmpty
          ? known
          : element is String && RegExp(r'^e\d+$').hasMatch(element)
          ? element
          : null;
      String? word(String argument) => switch (arguments[argument]) {
        final String value => value,
        _ => null,
      };
      // Only what the tool reads: the rest would be the agent's own words on the card.
      return switch (tool) {
        'enter_text' => AppAction(
          tool: tool,
          target: target,
          text: word('text'),
          submit: arguments['submit'] == true,
        ),
        'scroll' => AppAction(
          tool: tool,
          target: target,
          direction: word('direction'),
          until: word('until'),
        ),
        _ => AppAction(
          tool: tool,
          target: target,
          point: element == null && x is num && y is num ? '$x,$y' : null,
        ),
      };
    }
    return null;
  }

  /// `tap`, `enter_text` or `scroll`.
  final String tool;

  /// What it is on: the text of a button, or the name the agent used when the app knows no better.
  /// With a [point] it is what the agent's last list had there.
  final String? target;

  /// The point to tap instead of an element, for example `10,20`.
  final String? point;

  /// The text to type.
  final String? text;

  /// Whether the action key is pressed after typing.
  final bool submit;

  /// Where to scroll: `up`, `down`, `left` or `right`.
  final String? direction;

  /// The text to scroll to.
  final String? until;

  /// The action in short, for a list or a log.
  String get summary => <String>[
    tool,
    ?direction,
    ?point,
    if (until ?? target case final what?)
      if (point == null) '"$what"' else '("$what")',
  ].join(' ');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppAction &&
          other.tool == tool &&
          other.target == target &&
          other.point == point &&
          other.text == text &&
          other.submit == submit &&
          other.direction == direction &&
          other.until == until;

  @override
  int get hashCode => Object.hash(tool, target, point, text, submit, direction, until);

  @override
  String toString() => 'AppAction($summary)';
}
