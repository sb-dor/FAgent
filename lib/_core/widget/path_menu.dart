import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

enum _PathAction { close, openExternally, reveal, copy, copyRelative }

/// Shows the context menu of the file or folder at the absolute [path] at [position] (global).
///
/// It copies the path, and the one relative to [root] when [path] lies inside it. A row whose
/// callback is `null` is left out.
Future<void> showPathMenu({
  required BuildContext context,
  required Offset position,
  required String path,
  String? root,
  VoidCallback? onClose,
  VoidCallback? onOpenExternally,
  VoidCallback? onReveal,
}) async {
  final localization = Localization.of(context);
  final relative = root != null && root.isNotEmpty && p.isWithin(root, path)
      ? p.relative(path, from: root)
      : null;
  final action = await showAppMenu<_PathAction>(
    context: context,
    anchor: Rect.fromLTWH(position.dx, position.dy, 0, 0),
    width: 260,
    sections: <AppMenuSection<_PathAction>>[
      if (onClose != null)
        AppMenuSection<_PathAction>(
          items: <AppMenuItem<_PathAction>>[
            AppMenuItem<_PathAction>(
              value: _PathAction.close,
              title: localization.close,
              icon: Icons.close,
            ),
          ],
        ),
      AppMenuSection<_PathAction>(
        items: <AppMenuItem<_PathAction>>[
          if (onOpenExternally != null)
            AppMenuItem<_PathAction>(
              value: _PathAction.openExternally,
              title: localization.codeOpenExternally,
              icon: Icons.open_in_new,
            ),
          if (onReveal != null)
            AppMenuItem<_PathAction>(
              value: _PathAction.reveal,
              title: localization.showInFinder,
              icon: Icons.folder_open_outlined,
            ),
          AppMenuItem<_PathAction>(
            value: _PathAction.copy,
            title: localization.copyPath,
            icon: Icons.copy,
          ),
          if (relative != null)
            AppMenuItem<_PathAction>(
              value: _PathAction.copyRelative,
              title: localization.copyRelativePath,
              icon: Icons.copy,
            ),
        ],
      ),
    ],
  );
  switch (action) {
    case _PathAction.close:
      onClose?.call();
    case _PathAction.openExternally:
      onOpenExternally?.call();
    case _PathAction.reveal:
      onReveal?.call();
    case _PathAction.copy:
      await Clipboard.setData(ClipboardData(text: path));
    case _PathAction.copyRelative:
      await Clipboard.setData(ClipboardData(text: relative!));
    case null:
      break;
  }
}
