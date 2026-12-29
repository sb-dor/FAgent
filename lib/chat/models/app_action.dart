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
      final (text, direction, until) = (
        arguments['text'],
        arguments['direction'],
        arguments['until'],
      );
      return AppAction(
        tool: tool,
        target: known is String && known.isNotEmpty
            ? known
            : element is String
            ? element
            : x is num && y is num
            ? '$x,$y'
            : null,
        text: text is String ? text : null,
        submit: arguments['submit'] == true,
        direction: direction is String ? direction : null,
        until: until is String ? until : null,
      );
    }
    return null;
  }

  /// `tap`, `enter_text` or `scroll`.
  final String tool;

  /// What it is on: the text of a button, the name the agent used when the app knows no better, or
  /// a point (`10,20`).
  final String? target;

  /// The text to type.
  final String? text;

  /// Whether the action key is pressed after typing.
  final bool submit;

  /// Where to scroll: `up`, `down`, `left` or `right`.
  final String? direction;

  /// The text to scroll to.
  final String? until;

  /// The action in short, for a list or a log.
  String get summary =>
      <String>[tool, ?direction, if (until ?? target case final what?) '"$what"'].join(' ');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppAction &&
          other.tool == tool &&
          other.target == target &&
          other.text == text &&
          other.submit == submit &&
          other.direction == direction &&
          other.until == until;

  @override
  int get hashCode => Object.hash(tool, target, text, submit, direction, until);

  @override
  String toString() => 'AppAction($summary)';
}
