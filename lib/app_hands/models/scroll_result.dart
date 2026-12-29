import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';

/// Where the content that is wanted lies: scrolling down shows what is below.
enum ScrollTowards { up, down, left, right }

/// What scrolling did.
@immutable
final class ScrollResult {
  /// Creates the result.
  const ScrollResult({required this.moved, this.left, this.found});

  /// How far the content moved, in logical pixels.
  final double moved;

  /// How far it can still go that way; `null` when that is not known.
  final double? left;

  /// The element or the text that was looked for, once it is seen.
  final UiElement? found;
}
