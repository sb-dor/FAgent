import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:flutter_code_agent/snippets/controller/snippets_controller.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/widgets/snippets_config_widget.dart';
import 'package:material_ui/material_ui.dart';

/// {@template builtin_snippets_row}
/// The row "Flutter snippets" of Settings: whether the editor offers the built-in set.
/// {@endtemplate}
class BuiltinSnippetsRow extends StatelessWidget {
  /// {@macro builtin_snippets_row}
  const BuiltinSnippetsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final controller = AppSettingsConfigInhWidget.of(context).controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SettingsRow(
        label: localization.settingsFlutterSnippets,
        hint: localization.settingsFlutterSnippetsHint,
        control: Switch(
          value: controller.settings.flutterSnippets,
          onChanged: (value) => controller.update((s) => s.copyWith(flutterSnippets: value)),
        ),
      ),
    );
  }
}

/// {@template user_snippets_row}
/// The row "My snippets" of Settings: what is in the user's file, or what is wrong with it, and
/// the button that opens it. Needs a [SnippetsConfigWidget] above.
/// {@endtemplate}
class UserSnippetsRow extends StatelessWidget {
  /// {@macro user_snippets_row}
  const UserSnippetsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final controller = SnippetsConfigInhWidget.of(context).controller;
    return StateConsumer<SnippetsController, SnippetsState>(
      controller: controller,
      builder: (context, state, _) => SettingsRow(
        label: localization.settingsMySnippets,
        hint: switch (state) {
          Snippets$ErrorState(:final error) => errorText(localization, error),
          _ => _fileText(localization, state.file),
        },
        hintIsError:
            state is Snippets$ErrorState ||
            state.file is UserSnippets$Broken ||
            state.file is UserSnippets$Unreadable,
        control: CompactButton(
          label: localization.settingsOpen,
          onPressed: controller.openUserFile,
        ),
      ),
    );
  }

  static String _fileText(GeneratedLocalization localization, UserSnippets? file) => switch (file) {
    // An empty line until the file was read, so that the row does not grow.
    null => '',
    UserSnippets$Missing() => localization.settingsMySnippetsCount(0),
    UserSnippets$Loaded(:final count) => localization.settingsMySnippetsCount(count),
    UserSnippets$Unreadable() => localization.settingsMySnippetsUnreadable,
    UserSnippets$Broken(:final line, :final problem) => switch (problem) {
      SnippetFileProblem.missingComma => localization.settingsMySnippetsMissingComma(line),
      SnippetFileProblem.unexpectedEnd => localization.settingsMySnippetsUnexpectedEnd(line),
      SnippetFileProblem.syntax => localization.settingsMySnippetsSyntax(line),
    },
  };
}
