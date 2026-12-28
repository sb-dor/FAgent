import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';

/// {@template restore_selection}
/// Which files of a [RestorePreview] the user wants back.
/// {@endtemplate}
class RestoreSelection with ChangeNotifier {
  Set<String> _paths = const <String>{};

  /// The selected files.
  Set<String> get paths => _paths;

  /// Starts over with what [preview] selects at first.
  void reset(RestorePreview preview) {
    _paths = <String>{
      for (final entry in preview.entries)
        if (entry.selected) entry.path,
    };
    notifyListeners();
  }

  /// Selects [entry], or no longer; one that is not kept cannot be selected.
  void toggle(RestoreEntry entry) {
    if (!entry.isKept) return;
    _paths = _paths.contains(entry.path)
        ? (<String>{..._paths}..remove(entry.path))
        : <String>{..._paths, entry.path};
    notifyListeners();
  }
}
