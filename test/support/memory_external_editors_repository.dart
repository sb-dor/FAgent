import 'package:flutter_code_agent/external_editors/data/external_editors_repository.dart';
import 'package:flutter_code_agent/external_editors/models/external_editor.dart';

/// Editors a test says are there; opens nothing.
final class MemoryExternalEditorsRepository implements IExternalEditorsRepository {
  /// What [installed] answers.
  List<ExternalEditor> editors = const <ExternalEditor>[];

  /// What was opened, in order.
  final List<(ExternalEditor, String)> opened = <(ExternalEditor, String)>[];

  /// Thrown by [open] when it is set.
  Exception? error;

  @override
  Future<List<ExternalEditor>> installed() async => editors;

  @override
  bool canOpen(ExternalEditor editor, String folder) => editor != ExternalEditor.xcode;

  @override
  Future<void> open(ExternalEditor editor, String folder) async {
    if (error case final error?) throw error;
    opened.add((editor, folder));
  }
}
