import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';

/// {@template workspace_layout}
/// Which panes right of the sidebar fit, and how wide they may be.
///
/// When room is short the chat narrows first, then the right pane, then the explorer hides, and in
/// Both the right pane finally takes the code's place. Nothing stored is changed by this.
/// {@endtemplate}
@immutable
class WorkspaceLayout {
  const WorkspaceLayout._({
    required this.chatVisible,
    required this.codeVisible,
    required this.explorerVisible,
    required this.explorerMaxWidth,
    required this.rightPaneVisible,
    required this.rightPaneMaxWidth,
    required this._codeMinWidth,
  });

  /// {@macro workspace_layout}
  ///
  /// [available] is the width right of the sidebar; [rightPaneVisible] is the setting
  /// (`null`: never toggled) and [wide] whether the window opens the pane by default.
  factory WorkspaceLayout.of({
    required double available,
    required CodeViewMode mode,
    required double explorerWidth,
    required bool? rightPaneVisible,
    required bool wide,
  }) {
    final chat = mode != CodeViewMode.code;
    final chatMin = chat ? kMinChatWidth : 0.0;
    final explorerCodeMin = explorerWidth + kPaneDividerWidth + kMinEditorWidth;
    // What the chat (and its divider) and the code take at their narrowest.
    double centreMin(double codeMin) => chatMin + (chat ? kPaneDividerWidth : 0) + codeMin;
    bool fits(double codeMin, {required bool pane}) =>
        centreMin(codeMin) + (pane ? AppSettings.minRightPaneWidth : 0) <= available;

    // By default the pane does not open in Both at the price of the explorer or the code. An
    // explorer narrower than its default does not count, or dragging it would open the pane.
    final roomyCodeMin =
        math.max(explorerWidth, kDefaultExplorerWidth) + kPaneDividerWidth + kMinEditorWidth;
    final pane =
        rightPaneVisible ?? (wide && (mode != CodeViewMode.both || fits(roomyCodeMin, pane: true)));

    final wantsCode = mode != CodeViewMode.chat;
    final explorer = wantsCode && fits(explorerCodeMin, pane: pane);
    // Alone, the code always stays; beside the chat it gives way to the right pane.
    final code =
        wantsCode && (explorer || mode == CodeViewMode.code || fits(kMinEditorWidth, pane: pane));
    final codeMin = explorer ? explorerCodeMin : kMinEditorWidth;

    final paneMax = available - (code ? centreMin(codeMin) : chatMin);

    return WorkspaceLayout._(
      chatVisible: chat,
      codeVisible: code,
      explorerVisible: explorer,
      explorerMaxWidth:
          available -
          centreMin(explorerCodeMin - explorerWidth) -
          (pane ? AppSettings.minRightPaneWidth : 0),
      rightPaneVisible: pane,
      rightPaneMaxWidth: paneMax,
      codeMinWidth: code ? codeMin : null,
    );
  }

  /// Whether the chat is shown.
  final bool chatVisible;

  /// Whether the editor is shown; in Both also `false` when there is no room for it.
  final bool codeVisible;

  /// Whether the explorer is shown beside the editor.
  final bool explorerVisible;

  /// The widest the explorer may be dragged: any wider, it would no longer fit and hide.
  final double explorerMaxWidth;

  /// Whether the right pane is shown.
  final bool rightPaneVisible;

  /// The widest the room lets the right pane be.
  final double rightPaneMaxWidth;

  /// The narrowest the explorer and the editor may be together; `null` without the code.
  final double? _codeMinWidth;

  /// The width the right pane is drawn at when shown: the [stored] (or dragged) one, within its own
  /// limits and as far as the room allows.
  double rightPaneWidth({required double stored}) => math.max(
    AppSettings.minRightPaneWidth,
    math.min(stored, math.min(rightPaneMaxWidth, AppSettings.maxRightPaneWidth)),
  );

  /// The chat's width when [centre] is left for the chat and the code.
  double chatWidth({required double centre, required double stored}) {
    final codeMin = _codeMinWidth;
    if (codeMin == null) return centre;
    return math.max(kMinChatWidth, math.min(stored, centre - kPaneDividerWidth - codeMin));
  }
}
