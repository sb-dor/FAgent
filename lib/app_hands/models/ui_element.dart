import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

/// Something on the screen of the running app: what can be tapped or typed into, or a text.
@immutable
final class UiElement {
  /// Creates an element.
  const UiElement({
    required this.text,
    required this.visible,
    this.id,
    this.kind,
    this.key,
    this.value,
    this.hiddenLength,
    this.readOnly = false,
    this.checked,
    this.selected = false,
    this.place,
  });

  /// Reads an item of the program that lists the screen; [id] is the name the agent gets for it.
  factory UiElement.fromJson(Map<String, Object?> json, {String? id}) {
    final x = json['x'];
    final y = json['y'];
    final width = json['width'];
    final height = json['height'];
    return UiElement(
      id: id,
      kind: json['kind'] as String?,
      text: json['text'] as String? ?? '',
      key: json['key'] as String?,
      value: json['value'] as String?,
      hiddenLength: (json['hiddenLength'] as num?)?.toInt(),
      readOnly: json['readOnly'] == true,
      checked: json['checked'] is bool ? json['checked']! as bool : null,
      selected: json['selected'] == true,
      visible: json['visible'] == true,
      place: x is num && y is num && width is num && height is num
          ? Rect.fromLTWH(x.toDouble(), y.toDouble(), width.toDouble(), height.toDouble())
          : null,
    );
  }

  /// How much of a text the agent gets.
  static const int textLimit = 200;

  /// How the agent names it, for example `e17`; `null` for a text, which cannot be touched.
  final String? id;

  /// The class of the widget, for example `FilledButton`; `null` for a text.
  final String? kind;

  /// The text on it, its label or its tooltip; empty when it has none.
  final String text;

  /// The value of the `ValueKey` of the widget.
  final String? key;

  /// The text of a field or the value of a slider; `null` for a hidden field.
  final String? value;

  /// The length of the text of a field that hides it (a password).
  final int? hiddenLength;

  /// Whether the user cannot type into the field.
  final bool readOnly;

  /// Whether a switch or a checkbox is on; `null` for one between, and for everything else.
  final bool? checked;

  /// Whether a chip or a list tile is selected.
  final bool selected;

  /// Whether a tap reaches it.
  final bool visible;

  /// The part of it inside the window, in logical pixels; `null` when it is outside.
  final Rect? place;

  /// What it is, for a person: `"Add"`, or the class when it has no text.
  String get label => text.isNotEmpty ? _short(text) : key ?? kind ?? '';

  /// One line for the agent.
  String forAgent() => <String>[
    id ?? '-',
    ?kind,
    if (text.isNotEmpty) _quoted(text),
    if (key case final key?) 'key=$key',
    if (value case final value?) 'value=${_quoted(value)}',
    if (hiddenLength case final length?) 'value hidden ($length characters)',
    if (checked == true) 'on',
    if (checked == false) 'off',
    if (selected) 'selected',
    if (readOnly) 'read-only',
    if (place case final place?) ...<String>[
      if (!visible) 'covered',
      'at ${place.left.round()},${place.top.round()} ${place.width.round()}x${place.height.round()}',
    ] else
      'off screen',
  ].join(' ');

  static String _quoted(String text) => jsonEncode(_short(text));

  static String _short(String text) {
    final runes = text.runes;
    return runes.length <= textLimit ? text : '${String.fromCharCodes(runes.take(textLimit))}…';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UiElement &&
          other.id == id &&
          other.kind == kind &&
          other.text == text &&
          other.key == key &&
          other.value == value &&
          other.hiddenLength == hiddenLength &&
          other.readOnly == readOnly &&
          other.checked == checked &&
          other.selected == selected &&
          other.visible == visible &&
          other.place == place;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    text,
    key,
    value,
    hiddenLength,
    readOnly,
    checked,
    selected,
    visible,
    place,
  );

  @override
  String toString() => 'UiElement(${forAgent()})';
}
