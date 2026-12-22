import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/workspace/models/workspace_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sidebar and its divider.
const double _sidebar = 237;
const double _explorer = 240;
const double _storedChat = 420;
const double _storedRightPane = 380;

/// The widths the panes get, `null` for a hidden one. `code` is the explorer and the editor
/// together.
({double? chat, bool explorer, double? code, double? rightPane}) _widths(
  CodeViewMode mode,
  double window, {
  required bool sidebar,
  required bool rightPane,
}) {
  final available = window - (sidebar ? _sidebar : 0);
  final layout = WorkspaceLayout.of(
    available: available,
    mode: mode,
    explorerWidth: _explorer,
    rightPaneVisible: rightPane,
    wide: true,
  );
  final pane = layout.rightPaneVisible ? layout.rightPaneWidth(stored: _storedRightPane) : null;
  final centre = available - (pane ?? 0);
  final chat = layout.chatVisible ? layout.chatWidth(centre: centre, stored: _storedChat) : null;
  final code = layout.codeVisible ? centre - (chat == null ? 0 : chat + 5) : null;
  return (chat: chat, explorer: layout.explorerVisible, code: code, rightPane: pane);
}

void main() {
  const both = CodeViewMode.both;
  const code = CodeViewMode.code;
  const chat = CodeViewMode.chat;

  // mode, window, sidebar, right pane → chat, explorer, code, right pane
  const table = <(CodeViewMode, double, bool, bool, double?, bool, double?, double?)>[
    (both, 900, true, false, 338, false, 320, null),
    (both, 900, false, false, 330, true, 565, null),
    (both, 1100, true, false, 420, false, 438, null),
    (both, 1219, true, false, 412, true, 565, null),
    (both, 1512, true, false, 420, true, 850, null),
    (both, 900, true, true, 320, false, null, 343),
    (both, 1100, true, true, 483, false, null, 380),
    (both, 1100, false, true, 395, false, 320, 380),
    (both, 1219, true, true, 602, false, null, 380),
    (both, 1222, true, true, 320, false, 320, 340),
    (both, 1219, false, true, 420, false, 414, 380),
    (both, 1512, true, true, 325, true, 565, 380),
    (code, 900, true, false, null, true, 663, null),
    (code, 900, true, true, null, false, 320, 343),
    (code, 1100, true, true, null, false, 483, 380),
    (code, 1219, true, true, null, true, 602, 380),
    (chat, 900, true, true, 320, false, null, 343),
  ];

  for (final (mode, window, sidebar, rightPane, chatWidth, explorer, codeWidth, pane) in table) {
    test('${mode.name} at ${window.toInt()}, sidebar $sidebar, right pane $rightPane', () {
      expect(_widths(mode, window, sidebar: sidebar, rightPane: rightPane), (
        chat: chatWidth,
        explorer: explorer,
        code: codeWidth,
        rightPane: pane,
      ));
    });
  }

  test('the right pane may take what the minimums of the others leave', () {
    double max(CodeViewMode mode, double window) => WorkspaceLayout.of(
      available: window - _sidebar,
      mode: mode,
      explorerWidth: _explorer,
      rightPaneVisible: true,
      wide: true,
    ).rightPaneMaxWidth;

    expect(max(chat, 1512), 955); // beside the chat
    expect(max(both, 1512), 385); // beside the chat, the explorer and the editor
    expect(max(code, 1219), 417); // beside the explorer and the editor
    expect(max(both, 900), 343); // the code gave way
  });

  test('the right pane is drawn within its own limits and the room', () {
    double drawn(CodeViewMode mode, double window, double stored) => WorkspaceLayout.of(
      available: window - _sidebar,
      mode: mode,
      explorerWidth: _explorer,
      rightPaneVisible: true,
      wide: true,
    ).rightPaneWidth(stored: stored);

    expect(drawn(chat, 1512, 900), 560); // its widest, though there is more room
    expect(drawn(chat, 1512, 100), 340); // its narrowest
    expect(drawn(both, 1512, 900), 385); // the room
  });

  group('the right pane never toggled', () {
    bool open(CodeViewMode mode, double window, {bool wide = true, double explorer = _explorer}) =>
        WorkspaceLayout.of(
          available: window - _sidebar,
          mode: mode,
          explorerWidth: explorer,
          rightPaneVisible: null,
          wide: wide,
        ).rightPaneVisible;

    test('is open in Both only when the code and the explorer stay', () {
      expect(open(both, 1512), isTrue);
      expect(open(both, 1219), isFalse);
    });

    test('does not open in Both because the explorer got narrower than its default', () {
      expect(open(both, 1440), isFalse);
      expect(open(both, 1440, explorer: 180), isFalse);
      // A wider one still counts: there is no room for it and the pane.
      expect(open(both, 1512, explorer: 300), isFalse);
    });

    test('follows the window width in Chat and Code', () {
      expect(open(chat, 1100), isTrue);
      expect(open(code, 1100), isTrue);
      expect(open(chat, 1099, wide: false), isFalse);
      expect(open(code, 1099, wide: false), isFalse);
      expect(open(both, 1512, wide: false), isFalse);
    });
  });
}
