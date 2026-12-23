import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template licenses_dialog}
/// Flutter's [LicensePage] in a dialog: every package of the app and the notices added to the
/// `LicenseRegistry`. A dialog, because the back button of a page would be under the window
/// buttons.
/// {@endtemplate}
class LicensesDialog extends StatelessWidget {
  /// {@macro licenses_dialog}
  const LicensesDialog({super.key});

  /// Shows the dialog.
  static Future<void> show(BuildContext context) =>
      showDialog<void>(context: context, builder: (context) => const LicensesDialog());

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    // The page has a navigator of its own, whose routes keep Esc from the dialog.
    bindings: <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
    },
    child: Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 640),
        child: LicensePage(applicationName: Localization.of(context).appTitle),
      ),
    ),
  );
}
