import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';

/// What is on the screen of the running app.
@immutable
final class AppScreen {
  /// Creates the screen; [elements] may come in any order.
  factory AppScreen({
    required double width,
    required double height,
    required List<UiElement> elements,
  }) {
    final sorted = elements.toList()..sort(_byPlace);
    return AppScreen._(
      width: width,
      height: height,
      elements: List<UiElement>.unmodifiable(sorted.take(limit)),
      omitted: sorted.length > limit ? sorted.length - limit : 0,
    );
  }

  const AppScreen._({
    required this.width,
    required this.height,
    required this.elements,
    required this.omitted,
  });

  /// How many elements the agent gets.
  static const int limit = 200;

  /// The width of the window in logical pixels.
  final double width;

  /// The height of the window in logical pixels.
  final double height;

  /// From top to bottom and from left to right, at most [limit]; those outside the window last.
  final List<UiElement> elements;

  /// How many elements are left out.
  final int omitted;

  /// The list for the agent.
  String forAgent() => <String>[
    'Screen ${width.round()}x${height.round()}, logical pixels',
    if (elements.isEmpty) 'Nothing on it can be read or tapped.',
    for (final element in elements) element.forAgent(),
    if (omitted > 0) '$omitted more are left out.',
  ].join('\n');

  /// Elements whose tops differ by a few pixels are in one row.
  static int _byPlace(UiElement a, UiElement b) {
    final (first, second) = (a.place, b.place);
    if (first == null || second == null) {
      return (first == null ? 1 : 0).compareTo(second == null ? 1 : 0);
    }
    final rows = (first.top / 10).round().compareTo((second.top / 10).round());
    return rows != 0 ? rows : first.left.compareTo(second.left);
  }
}
