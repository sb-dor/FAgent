import 'dart:async';

import 'package:flutter_code_agent/app_hands/data/app_hands_client.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_programs.dart';
import 'package:flutter_code_agent/app_hands/models/app_screen.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_hands/models/scroll_result.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';
import 'package:flutter_code_agent/app_run/models/build_mode.dart';
import 'package:flutter_code_agent/app_run/models/run_state.dart';
import 'package:l/l.dart' show l;

export 'package:flutter_code_agent/app_hands/models/scroll_result.dart';

/// Sees and touches the running debug app of a project.
///
/// Every method but [known] and [dispose] throws a [HandsFailure] when it cannot do its work. The
/// actions return once the app is still, or after a short while when it never is.
abstract interface class IAppHandsRepository {
  /// What is on the screen now. The names of the elements hold until the next call.
  Future<AppScreen> screen(int projectId);

  /// Taps [element], a name [screen] gave; returns what was tapped.
  Future<UiElement> tap(int projectId, String element);

  /// Taps the point [x], [y] in logical pixels.
  Future<void> tapAt(int projectId, double x, double y);

  /// Replaces the text of the field [element] with [text] and presses the action key of the keyboard
  /// when [submit] is set. Returns the field as it is then; `null` when it is gone.
  Future<UiElement?> enterText(int projectId, String element, String text, {bool submit = false});

  /// Scrolls [towards] by [distance], or by most of what is seen: the largest scroll view, or the
  /// one around [element]. With [until] it scrolls on until an element or a text with that text is
  /// seen, or the end is reached.
  Future<ScrollResult> scroll(
    int projectId,
    ScrollTowards towards, {
    double? distance,
    String? until,
    String? element,
  });

  /// [element] as the last list had it; `null` when it is not in it.
  UiElement? known(int projectId, String element);

  /// Closes the connections.
  Future<void> dispose();
}

/// {@template app_hands_repository}
/// [IAppHandsRepository] over an [AppHandsClient] per project, opened at the first call and closed
/// when the run ends or moves to another address.
///
/// The calls of a project run one after the other: an agent may send several at once.
/// {@endtemplate}
final class AppHandsRepositoryImpl implements IAppHandsRepository {
  /// {@macro app_hands_repository}
  ///
  /// The app is still when it was asked twice, [poll] apart, and had no frame to draw; [stillness]
  /// is how long that may take. [loading] is how long a list may take to load more at its end, and
  /// [starting] how long an app that just started may take to say where it can be debugged.
  AppHandsRepositoryImpl({
    required this._currentRun,
    required this._watchRun,
    this._connect = AppHandsClient.connect,
    this._poll = const Duration(milliseconds: 100),
    this._stillness = const Duration(seconds: 2),
    this._loading = const Duration(seconds: 1),
    this._starting = const Duration(seconds: 10),
  });

  /// How often one call scrolls at most.
  static const int maxScrolls = 50;

  /// How long one call scrolls at most.
  static const Duration maxScrollTime = Duration(seconds: 30);

  final RunState Function(int projectId) _currentRun;
  final Stream<RunState> Function(int projectId) _watchRun;
  final Future<AppHandsClient> Function(Uri vmServiceUri) _connect;
  final Duration _poll;
  final Duration _stillness;
  final Duration _loading;
  final Duration _starting;

  final Map<int, _ProjectHands> _projects = <int, _ProjectHands>{};
  bool _disposed = false;

  @override
  Future<AppScreen> screen(int projectId) => _act(projectId, (hands) async {
    // After a hot restart, or while a page slides in, the screen is not there yet.
    await _untilStill(hands);
    final answer = await hands.run(screenProgram());
    hands.project.elements.clear();
    return AppScreen(
      width: (answer['width']! as num).toDouble(),
      height: (answer['height']! as num).toDouble(),
      elements: <UiElement>[
        if (answer['items'] case final List<Object?> items)
          for (final item in items) hands.remember(item),
      ],
    );
  });

  @override
  Future<UiElement> tap(int projectId, String element) => _act(projectId, (hands) async {
    final answer = await hands.run(tapElementProgram(hands.idOf(element)));
    _check(answer, element);
    await _untilStill(hands);
    return UiElement.fromJson(_object(answer['item']), id: element);
  });

  @override
  Future<void> tapAt(int projectId, double x, double y) => _act(projectId, (hands) async {
    final answer = await hands.run(tapPointProgram(x, y));
    if (answer['outside'] == true) {
      throw HandsFailure('The point ${x.round()},${y.round()} is outside the window.');
    }
    await _untilStill(hands);
  });

  @override
  Future<UiElement?> enterText(int projectId, String element, String text, {bool submit = false}) =>
      _act(projectId, (hands) async {
        final id = hands.idOf(element);
        _check(await hands.run(enterTextProgram(id, text, submit: submit)), element);
        await _untilStill(hands);
        try {
          final after = await hands.run(readFieldProgram(id));
          return after['item'] == null
              ? null
              : UiElement.fromJson(_object(after['item']), id: element);
        } on HandsFailure {
          return null; // The text was sent; what came of it cannot be read.
        }
      });

  @override
  Future<ScrollResult> scroll(
    int projectId,
    ScrollTowards towards, {
    double? distance,
    String? until,
    String? element,
  }) => _act(projectId, (hands) async {
    final program = scrollProgram(
      towards.name,
      distance: distance,
      until: until,
      id: element == null ? null : hands.idOf(element),
    );
    final time = Stopwatch()..start();
    var moved = 0.0;
    double? left;
    var ends = 0;
    for (var i = 0; i < maxScrolls && time.elapsed < maxScrollTime; i++) {
      final answer = await hands.run(program);
      if (answer['none'] == true) {
        throw HandsFailure('Nothing on the screen scrolls ${towards.name}.');
      }
      _check(answer, element);
      if (answer['item'] case final Object item) {
        return ScrollResult(moved: moved, left: left, found: hands.remember(item));
      }
      if (answer['end'] == true) {
        left = 0;
        // The list may load more now that its end is seen.
        if (until == null || ++ends > 1) break;
        await Future<void>.delayed(_loading);
        continue;
      }
      ends = 0;
      moved += (answer['moved']! as num).toDouble();
      left = (answer['left']! as num).toDouble();
      await _untilStill(hands);
      if (until == null) break;
    }
    return ScrollResult(moved: moved, left: left);
  });

  @override
  UiElement? known(int projectId, String element) => _projects[projectId]?.elements[element]?.$2;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await Future.wait<void>(<Future<void>>[
      for (final project in _projects.values) project.close(),
    ]);
  }

  /// Runs [action] once the calls of the project before it are done.
  Future<T> _act<T>(int projectId, Future<T> Function(_Hands hands) action) {
    final project = _projects.putIfAbsent(projectId, _ProjectHands.new);
    final result = project.last.then((_) async {
      final client = await _client(projectId, project);
      final isolate = await client.isolate();
      if (project.isolateId != isolate.id) {
        project
          ..isolateId = isolate.id
          ..elements.clear();
      }
      return action(_Hands(project, client, isolate));
    });
    project.last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Where the app of [projectId] can be debugged. A web app says so only after its start.
  Future<Uri> _address(int projectId) async {
    final time = Stopwatch()..start();
    for (;;) {
      if (_disposed) throw const HandsFailure('FAgent is closing.');
      final run = _currentRun(projectId);
      if (run is! RunRunning) throw const HandsFailure('App is not running');
      if (run.mode != BuildMode.debug) {
        throw const HandsFailure('The screen of the app can be used in debug mode only');
      }
      if (run.vmServiceUri case final uri?) return uri;
      if (time.elapsed > _starting) {
        throw HandsFailure(
          'There is no debug connection to the app on ${run.device.name}. If it is still starting, '
          'try again; the "Web Server" device never has one, run the app in Chrome instead.',
        );
      }
      await Future<void>.delayed(_poll);
    }
  }

  Future<AppHandsClient> _client(int projectId, _ProjectHands project) async {
    final uri = await _address(projectId);
    if (project.client case final client? when project.uri == uri && !client.isClosed) {
      return client;
    }
    await project.close();
    final AppHandsClient client;
    try {
      client = await _connect(uri);
    } on Object catch (error, stackTrace) {
      l.w('App hands | cannot connect to the app of $projectId: $error', stackTrace);
      throw const HandsFailure('Cannot connect to the app.');
    }
    if (_disposed) {
      await client.close();
      throw const HandsFailure('FAgent is closing.');
    }
    project
      ..client = client
      ..uri = uri
      ..stopFollowing = _watchRun(projectId).listen((state) {
        if (state is RunRunning && state.vmServiceUri == uri) return;
        if (identical(project.client, client)) unawaited(project.close());
      }).cancel;
    return client;
  }

  /// Waits until the app has nothing to draw. The action is done by then: an app that went away
  /// because of it is no failure.
  Future<void> _untilStill(_Hands hands) async {
    final time = Stopwatch()..start();
    try {
      for (var quiet = 0; quiet < 2 && time.elapsed < _stillness;) {
        await Future<void>.delayed(_poll);
        quiet = await hands.client.isMoving(hands.isolate) ? 0 : quiet + 1;
      }
    } on HandsFailure catch (failure) {
      l.v6('App hands | the app is gone after an action: $failure');
    }
  }

  static void _check(Map<String, Object?> answer, String? element) {
    if (answer['gone'] == true) {
      throw HandsFailure('$element is no longer there. Call ui_elements again.');
    }
    if (answer['hidden'] == true) {
      throw HandsFailure(
        'A tap does not reach $element: it is covered or off screen. scroll to it, or close what '
        'covers it.',
      );
    }
    if (answer['notField'] == true) throw HandsFailure('$element is not a text field.');
    if (answer['readOnly'] == true) throw HandsFailure('$element is read-only.');
  }

  static Map<String, Object?> _object(Object? value) =>
      Map<String, Object?>.from(value! as Map<Object?, Object?>);
}

/// What is known of the app of one project.
final class _ProjectHands {
  AppHandsClient? client;
  Uri? uri;

  /// Ends the subscription to the run [client] belongs to.
  Future<void> Function()? stopFollowing;

  /// The isolate the [elements] are of.
  String? isolateId;

  /// The elements of the last list by the name the agent has for them, with their inspector ids.
  final Map<String, (String, UiElement)> elements = <String, (String, UiElement)>{};

  /// How many names were given. A name is never used again, so an old one cannot mean another
  /// element.
  int names = 0;

  /// Completes when the last call is done; never fails.
  Future<void> last = Future<void>.value();

  Future<void> close() async {
    final (client, stopFollowing) = (this.client, this.stopFollowing);
    this.client = null;
    this.stopFollowing = null;
    uri = null;
    isolateId = null;
    elements.clear();
    await stopFollowing?.call();
    await client?.close();
  }
}

/// One call to the app.
final class _Hands {
  const _Hands(this.project, this.client, this.isolate);

  final _ProjectHands project;
  final AppHandsClient client;
  final AppIsolate isolate;

  Future<Map<String, Object?>> run(String program) => client.run(isolate, program);

  /// The inspector id of [element].
  String idOf(String element) =>
      project.elements[element]?.$1 ??
      (throw HandsFailure('There is no $element on the screen any more. Call ui_elements again.'));

  /// Makes an element of an item the app answered, and names it when it can be touched.
  UiElement remember(Object? item) {
    final json = AppHandsRepositoryImpl._object(item);
    final id = json['id'];
    if (id is! String) return UiElement.fromJson(json);
    final name = 'e${++project.names}';
    final element = UiElement.fromJson(json, id: name);
    project.elements[name] = (id, element);
    return element;
  }
}
