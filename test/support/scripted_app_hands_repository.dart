import 'dart:ui' show Offset;

import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_hands/models/app_screen.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';

/// Hands that touch no app: they show [elements], remember what was asked in [calls] and answer as
/// the test says.
final class ScriptedAppHandsRepository implements IAppHandsRepository {
  /// Creates the hands over a screen with [elements].
  ScriptedAppHandsRepository({this.elements = const <UiElement>[]});

  /// What is on the screen.
  List<UiElement> elements;

  /// The calls so far, in words.
  final List<String> calls = <String>[];

  /// When set, every call fails with it.
  HandsFailure? failure;

  /// What happens in the app during an action, for example an error it prints.
  void Function()? onAction;

  /// What [enterText] returns.
  UiElement? field;

  /// What [scroll] returns.
  ScrollResult scrolled = const ScrollResult(moved: 300, left: 500);

  /// Whether [dispose] was called.
  bool disposed = false;

  Future<void> _act(String call) async {
    calls.add(call);
    onAction?.call();
    if (failure case final failure?) throw failure;
  }

  @override
  Future<AppScreen> screen(int projectId) async {
    await _act('screen $projectId');
    return AppScreen(width: 800, height: 600, elements: elements);
  }

  @override
  Future<UiElement> tap(int projectId, String element) async {
    await _act('tap $projectId $element');
    return known(projectId, element)!;
  }

  @override
  Future<void> tapAt(int projectId, double x, double y) => _act('tapAt $projectId $x $y');

  @override
  Future<UiElement?> enterText(
    int projectId,
    String element,
    String text, {
    bool submit = false,
  }) async {
    await _act('enterText $projectId $element "$text" $submit');
    return field;
  }

  @override
  Future<ScrollResult> scroll(
    int projectId,
    ScrollTowards towards, {
    double? distance,
    String? until,
    String? element,
  }) async {
    await _act('scroll $projectId ${towards.name} $distance $until $element');
    return scrolled;
  }

  @override
  UiElement? known(int projectId, String element) =>
      elements.where((e) => e.id == element).firstOrNull;

  @override
  UiElement? knownAt(int projectId, double x, double y) =>
      elements.where((e) => e.place?.contains(Offset(x, y)) ?? false).firstOrNull;

  @override
  Future<void> dispose() async => disposed = true;
}
