import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:meta/meta.dart';

export 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';

/// The name that can be changed; `name` is empty for a constructor without one.
typedef DartRenameTarget = ({LspRange range, String name});

/// Either is `null`: no name there, or no reason given.
typedef DartRenameStart = ({DartRenameTarget? target, String? message});

/// What a rename changes, or the server's reason for none; both are `null` where it has neither.
typedef DartRenameAnswer = ({DartProjectEdit? edit, String? message});

/// The member that another one overrides (for a class its superclass); `place` is `null` when there is
/// none.
typedef DartOverridden = ({LspLocation? place});

/// {@template dart_project_edit}
/// Edits by absolute path, and the file that gets another name.
/// {@endtemplate}
@immutable
final class DartProjectEdit {
  /// {@macro dart_project_edit}
  const DartProjectEdit(this.files, {this.fileRename});

  /// Parses a `WorkspaceEdit` with `documentChanges`; `null` for `null`, a malformed entry, a uri
  /// that is no file, a path listed twice, more than one file operation, or one other than
  /// `rename`.
  static DartProjectEdit? fromJson(Object? json) {
    if (json case {'documentChanges': final List<Object?> entries}) {
      final files = <String, List<LspTextEdit>>{};
      ({String from, String to})? fileRename;
      for (final entry in entries) {
        switch (entry) {
          case {'kind': 'rename', 'oldUri': final String oldUri, 'newUri': final String newUri}:
            final from = lspFilePath(oldUri);
            final to = lspFilePath(newUri);
            if (from == null || to == null || fileRename != null) return null;
            fileRename = (from: from, to: to);
          case {'textDocument': {'uri': final String uri}, 'edits': final List<Object?> list}:
            final path = lspFilePath(uri);
            final edits = <LspTextEdit>[for (final edit in list) ?LspTextEdit.fromJson(edit)];
            // The ranges of a second entry would be those of the text the first one makes.
            if (path == null || files.containsKey(path) || edits.length != list.length) {
              return null;
            }
            files[path] = edits;
          default:
            return null;
        }
      }
      return DartProjectEdit(files, fileRename: fileRename);
    }
    return null;
  }

  /// The edits of each file, in the order the server listed them.
  final Map<String, List<LspTextEdit>> files;

  /// The file that gets another name; `null` when none does.
  final ({String from, String to})? fileRename;

  @override
  String toString() => 'DartProjectEdit(${files.length} files, $fileRename)';
}
