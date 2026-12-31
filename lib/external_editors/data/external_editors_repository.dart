import 'dart:io';

import 'package:flutter_code_agent/external_editors/models/external_editor.dart';
import 'package:path/path.dart' as p;

/// Finds the editors of the computer and opens projects in them.
abstract interface class IExternalEditorsRepository {
  /// The editors that are installed.
  Future<List<ExternalEditor>> installed();

  /// Whether [editor] has something to open in the project at [folder].
  bool canOpen(ExternalEditor editor, String folder);

  /// Opens the project at [folder] in [editor]. Throws when that fails.
  Future<void> open(ExternalEditor editor, String folder);
}

/// [IExternalEditorsRepository] of macOS; on other systems there are no editors.
final class ExternalEditorsRepositoryImpl implements IExternalEditorsRepository {
  /// Creates the repository; the applications are looked for in [applicationFolders].
  ExternalEditorsRepositoryImpl({
    required this._applicationFolders,
    this._runProcess = Process.run,
  });

  final List<String> _applicationFolders;
  final Future<ProcessResult> Function(String executable, List<String> arguments) _runProcess;

  @override
  Future<List<ExternalEditor>> installed() async => <ExternalEditor>[
    for (final editor in ExternalEditor.values)
      if (_applicationOf(editor) != null) editor,
  ];

  @override
  bool canOpen(ExternalEditor editor, String folder) => _targetOf(editor, folder) != null;

  @override
  Future<void> open(ExternalEditor editor, String folder) async {
    final application = _applicationOf(editor);
    final target = _targetOf(editor, folder);
    if (application == null || target == null || !FileSystemEntity.isDirectorySync(target)) {
      throw PathNotFoundException(
        application == null ? editor.bundles.first : target ?? folder,
        const OSError('No such file or directory', 2),
      );
    }
    final arguments = <String>['-a', application, target];
    final result = await _runProcess('open', arguments);
    if (result.exitCode != 0) {
      throw ProcessException('open', arguments, '${result.stderr}'.trim(), result.exitCode);
    }
  }

  String? _applicationOf(ExternalEditor editor) => <String>[
    for (final bundle in editor.bundles)
      for (final folder in _applicationFolders) p.join(folder, bundle),
  ].where(FileSystemEntity.isDirectorySync).firstOrNull;

  /// What [editor] opens: Xcode knows nothing of a Flutter project, only of its native parts.
  static String? _targetOf(ExternalEditor editor, String folder) => editor != ExternalEditor.xcode
      ? folder
      : <String>[
          for (final platform in <String>['ios', 'macos'])
            for (final name in <String>['Runner.xcworkspace', 'Runner.xcodeproj'])
              p.join(folder, platform, name),
        ].where(FileSystemEntity.isDirectorySync).firstOrNull;
}
