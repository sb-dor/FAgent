import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart' show lspFilePath;
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:meta/meta.dart';

/// What a closing bracket closes; `line` is the document line of that bracket.
typedef DartClosingLabel = ({String label, int line});

/// {@template dart_file_labels}
/// The closing labels of one file, as the server publishes them.
/// {@endtemplate}
@immutable
final class DartFileLabels {
  /// {@macro dart_file_labels}
  const DartFileLabels(this.path, this.labels);

  /// Parses the parameters of `dart/textDocument/publishClosingLabels`, leaving out malformed
  /// labels; `null` without a local file or a list.
  static DartFileLabels? fromJson(Object? json) {
    if (json case {'uri': final String uri, 'labels': final List<Object?> entries}) {
      final path = lspFilePath(uri);
      if (path == null) return null;
      return DartFileLabels(path, <DartClosingLabel>[
        for (final entry in entries)
          if (entry case {'label': final String label, 'range': final Object? range})
            if (LspRange.fromJson(range) case final range?) (label: label, line: range.end.line),
      ]);
    }
    return null;
  }

  /// The file's absolute path.
  final String path;

  /// All labels of the file: they replace the ones published before.
  final List<DartClosingLabel> labels;

  @override
  String toString() => 'DartFileLabels($path, ${labels.length})';
}
