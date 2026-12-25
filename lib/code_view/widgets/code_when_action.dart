import 'package:flutter/widgets.dart';

/// {@template code_when_action}
/// A [CallbackAction] that takes its key only while [enabled] says so; otherwise the editor
/// handles the key as always.
/// {@endtemplate}
final class CodeWhenAction<T extends Intent> extends CallbackAction<T> {
  /// {@macro code_when_action}
  CodeWhenAction({required this.enabled, required super.onInvoke, this.consumes});

  /// Whether the key is taken now.
  final bool Function() enabled;

  /// Which of the keys of the intent are taken; all when `null`.
  final bool Function(T intent)? consumes;

  @override
  bool get isActionEnabled => enabled();

  @override
  bool isEnabled(T intent) => enabled() && (consumes?.call(intent) ?? true);

  @override
  bool consumesKey(T intent) => enabled() && (consumes?.call(intent) ?? true);

  /// It is asked after the action ran, when what it closed no longer needs the key: the key was
  /// taken all the same.
  @override
  KeyEventResult toKeyEventResult(T intent, covariant Object? invokeResult) =>
      KeyEventResult.handled;
}
