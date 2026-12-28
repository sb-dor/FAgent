import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';

/// The localized words for what happened to a file that was restored.
String restoreKindLabel(GeneratedLocalization localization, RestoreKind kind) => switch (kind) {
  RestoreKind.revert => localization.restoreKindRevert,
  RestoreKind.recreate => localization.restoreKindRecreate,
  RestoreKind.delete => localization.restoreKindDelete,
};

/// The localized words for what a restore is about to do with a file.
String restorePlanLabel(GeneratedLocalization localization, RestoreKind kind) => switch (kind) {
  RestoreKind.revert => localization.restoreKindRevert,
  RestoreKind.recreate => localization.restoreWillRecreate,
  RestoreKind.delete => localization.restoreWillDelete,
};
