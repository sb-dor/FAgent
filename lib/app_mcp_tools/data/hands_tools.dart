import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/models/log_entry.dart';

/// The tools that see and touch the running debug app of the chat's project.
///
/// An answer to an action has the errors the app hit meanwhile; they get [late] to arrive.
List<AppMcpTool> handsTools({
  required IAppHandsRepository hands,
  required IAppRunRepository runs,
  Duration late = const Duration(milliseconds: 200),
}) {
  final actions = _Actions(runs: runs, late: late);
  return <AppMcpTool>[
    UiElementsTool(hands: hands),
    TapTool._(hands: hands, actions: actions),
    EnterTextTool._(hands: hands, actions: actions),
    ScrollTool._(hands: hands, actions: actions),
  ];
}

/// `ui_elements`: what is on the screen.
final class UiElementsTool implements AppMcpTool {
  /// Creates the tool.
  const UiElementsTool({required this._hands});

  final IAppHandsRepository _hands;

  @override
  String get name => 'ui_elements';

  @override
  String get description =>
      'Lists what is on the screen of the running app (debug mode only): what can be tapped or '
      'typed into, with a name (e1, e2, …) for tap, enter_text and scroll, and the texts. Each line '
      'has the widget class, the text, the key and the place in logical pixels. The names hold '
      'until the next call; call it again after the screen changed.';

  @override
  Map<String, Object?> get inputSchema => const {
    'type': 'object',
    'additionalProperties': false,
    'properties': <String, Object?>{},
  };

  @override
  Future<AppMcpResult> call(AppMcpCaller caller, Map<String, Object?> arguments) async {
    try {
      return AppMcpText((await _hands.screen(caller.projectId)).forAgent());
    } on HandsFailure catch (failure) {
      return AppMcpError(failure.message);
    }
  }
}

/// `tap`: an element of the last list, or a point.
final class TapTool implements AppMcpTool {
  const TapTool._({required this._hands, required this._actions});

  final IAppHandsRepository _hands;
  final _Actions _actions;

  @override
  String get name => 'tap';

  @override
  String get description =>
      'Taps in the running app (debug mode only) like a finger: an element of the last '
      'ui_elements, or a point in logical pixels when what you need is not in the list. The answer '
      'has the errors the app hit meanwhile. The user may be asked first.';

  @override
  Map<String, Object?> get inputSchema => const {
    'type': 'object',
    'additionalProperties': false,
    'properties': <String, Object?>{
      'element': {'type': 'string', 'description': 'A name from ui_elements, for example e3.'},
      'x': {'type': 'number', 'description': 'With y, instead of element.'},
      'y': {'type': 'number', 'description': 'With x, instead of element.'},
    },
  };

  @override
  Future<AppMcpResult> call(AppMcpCaller caller, Map<String, Object?> arguments) async =>
      switch (arguments) {
        {'element': final String element} when arguments['x'] == null && arguments['y'] == null =>
          _actions.run(
            caller,
            () async => 'Tapped "${(await _hands.tap(caller.projectId, element)).label}".',
          ),
        {'x': final num x, 'y': final num y} when arguments['element'] == null => _actions.run(
          caller,
          () async {
            await _hands.tapAt(caller.projectId, x.toDouble(), y.toDouble());
            return 'Tapped at $x,$y.';
          },
        ),
        _ => const AppMcpError('Give either element, or both x and y.'),
      };
}

/// `enter_text`: replaces the text of a field.
final class EnterTextTool implements AppMcpTool {
  const EnterTextTool._({required this._hands, required this._actions});

  final IAppHandsRepository _hands;
  final _Actions _actions;

  @override
  String get name => 'enter_text';

  @override
  String get description =>
      'Replaces the text of a field in the running app (debug mode only) as if it was typed. '
      'submit then presses the action key of the keyboard (Done, Next, Search). The answer has the '
      'field as it is then and the errors the app hit meanwhile. The user may be asked first.';

  @override
  Map<String, Object?> get inputSchema => const {
    'type': 'object',
    'additionalProperties': false,
    'properties': <String, Object?>{
      'element': {'type': 'string', 'description': 'The field, a name from ui_elements.'},
      'text': {'type': 'string', 'description': 'The new text; empty clears the field.'},
      'submit': {'type': 'boolean', 'description': 'Press the action key after typing.'},
    },
    'required': <String>['element', 'text'],
  };

  @override
  Future<AppMcpResult> call(AppMcpCaller caller, Map<String, Object?> arguments) async =>
      switch (arguments) {
        {'element': final String element, 'text': final String text} => _actions.run(
          caller,
          () async {
            final field = await _hands.enterText(
              caller.projectId,
              element,
              text,
              submit: arguments['submit'] == true,
            );
            return field == null
                ? 'The text was typed; the field is no longer on the screen.'
                : 'The field is now: ${field.forAgent()}';
          },
        ),
        _ => const AppMcpError('Give element and text.'),
      };
}

/// `scroll`: by a distance, or until something is seen.
final class ScrollTool implements AppMcpTool {
  const ScrollTool._({required this._hands, required this._actions});

  final IAppHandsRepository _hands;
  final _Actions _actions;

  @override
  String get name => 'scroll';

  @override
  String get description =>
      'Scrolls the running app (debug mode only): the largest list on the screen, or the one around '
      'element. down shows what is below. With until it scrolls on until that text is seen and '
      'gives the name of the element to tap; else it scrolls by distance in logical pixels, or by '
      'most of a screen. The answer has the errors the app hit meanwhile. The user may be asked first.';

  @override
  Map<String, Object?> get inputSchema => const {
    'type': 'object',
    'additionalProperties': false,
    'properties': <String, Object?>{
      'direction': {
        'type': 'string',
        'enum': <String>['up', 'down', 'left', 'right'],
      },
      'until': {'type': 'string', 'description': 'A part of the text to look for.'},
      'distance': {'type': 'number', 'description': 'Logical pixels; not with until.'},
      'element': {
        'type': 'string',
        'description': 'Something inside the list to scroll, a name from ui_elements.',
      },
    },
    'required': <String>['direction'],
  };

  @override
  Future<AppMcpResult> call(AppMcpCaller caller, Map<String, Object?> arguments) async {
    final towards = ScrollTowards.values.asNameMap()[arguments['direction']];
    if (towards == null) return const AppMcpError('direction is up, down, left or right.');
    final distance = arguments['distance'];
    if (distance != null && (distance is! num || distance <= 0)) {
      return const AppMcpError('distance is a number above 0.');
    }
    final until = arguments['until'];
    if (until != null && (until is! String || until.trim().isEmpty)) {
      return const AppMcpError('until is a part of the text to look for.');
    }
    final element = arguments['element'];
    return _actions.run(caller, () async {
      final result = await _hands.scroll(
        caller.projectId,
        towards,
        distance: (distance as num?)?.toDouble(),
        until: until as String?,
        element: element is String ? element : null,
      );
      final moved = 'Scrolled ${towards.name} by ${result.moved.round()}';
      if (result.found case final found?) return '$moved. Found: ${found.forAgent()}';
      final left = switch (result.left) {
        null => '',
        <= 0.5 => ', to the end',
        final left => ', ${left.round()} more to go',
      };
      return '$moved$left.${until == null ? '' : ' "$until" was not found.'}';
    });
  }
}

/// Runs an action and adds the errors the app hit meanwhile to its answer.
///
/// The actions of a project run one after the other, so that each has the errors of its own.
final class _Actions {
  _Actions({required this._runs, required this._late});

  /// How many errors and error lines an answer has at most.
  static const int _errors = 3;
  static const int _lines = 20;

  final IAppRunRepository _runs;
  final Duration _late;

  /// The last action of every project; it never fails.
  final Map<int, Future<void>> _last = <int, Future<void>>{};

  Future<AppMcpResult> run(AppMcpCaller caller, Future<String> Function() action) {
    final before = _last[caller.projectId] ?? Future<void>.value();
    final result = before.then((_) => _run(caller, action));
    _last[caller.projectId] = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<AppMcpResult> _run(AppMcpCaller caller, Future<String> Function() action) async {
    final before = _runs.recentLogs(caller.projectId).lastOrNull?.seq ?? -1;
    String? done;
    String? failed;
    try {
      done = await action();
    } on HandsFailure catch (failure) {
      failed = failure.message;
    }
    await Future<void>.delayed(_late);
    final errors = _errorsSince(caller.projectId, before);
    return failed == null ? AppMcpText('$done$errors') : AppMcpError('$failed$errors');
  }

  String _errorsSince(int projectId, int seq) {
    final entries = <LogEntry>[
      for (final entry in _runs.recentLogs(projectId))
        if (entry.seq > seq && (entry.error != null || entry.level == LogLevel.error)) entry,
    ];
    if (entries.isEmpty) return '';
    final reported = <String>[for (final entry in entries) ?entry.error?.forAgent()];
    // The lines of a reported error say the same again.
    final all = reported.isNotEmpty ? reported : <String>[for (final entry in entries) entry.text];
    final limit = reported.isNotEmpty ? _errors : _lines;
    return <String>[
      '\n\nThe app reported errors meanwhile:',
      all.take(limit).join(reported.isNotEmpty ? '\n\n---\n\n' : '\n'),
      if (all.length > limit) '${all.length - limit} more; see runtime_errors and app_logs.',
    ].join('\n');
  }
}
