import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// Where a link in an answer of the agent leads.
@immutable
sealed class AnswerLink {
  const AnswerLink();

  /// What [href] leads to: a page, an address of mail or a file in the folder [projectRoot]; `null`
  /// for anything else. The answer is the agent's, so nothing else is opened from it.
  static AnswerLink? parse(String href, {required String projectRoot}) {
    final (:target, :line) = _splitLine(href.trim());
    final scheme = _scheme.firstMatch(target)?.group(1)?.toLowerCase();
    final String path;
    switch (scheme) {
      case 'http' || 'https':
        // The whole of it: a page may end in `:80` or `#L3`.
        final url = Uri.tryParse(href.trim());
        return url == null || url.host.isEmpty ? null : WebLink(url);
      case 'mailto':
        final url = Uri.tryParse(href.trim());
        return url == null ? null : WebLink(url);
      case 'file':
        final url = Uri.tryParse(target);
        if (url == null || url.host.isNotEmpty) return null;
        path = _decoded(url.path);
      case null:
        // A heading of the file.
        path = _decoded(target.split('#').first);
      default:
        return null;
    }
    if (path.isEmpty) return null;
    final file = p.normalize(p.join(projectRoot, path));
    return p.isWithin(projectRoot, file) ? FileLink(file, line: line) : null;
  }

  static final RegExp _scheme = RegExp('^([a-zA-Z][a-zA-Z0-9+.-]*):');

  static final RegExp _loosePercent = RegExp('%(?![0-9a-fA-F]{2})');

  static String _decoded(String path) {
    // A `%` of its own.
    if (path.contains(_loosePercent)) return path;
    try {
      return Uri.decodeComponent(path);
    } on FormatException {
      return path;
    }
  }
}

/// A page or an address of mail, for the system to open.
final class WebLink extends AnswerLink {
  /// Creates the link.
  const WebLink(this.url);

  /// Its address.
  final Uri url;
}

/// A file of the project.
final class FileLink extends AnswerLink {
  /// Creates the link.
  const FileLink(this.path, {this.line});

  /// The full, normalized path.
  final String path;

  /// 1-based; `null` when the link names none.
  final int? line;
}

/// `:12`, `:12:5`, `:12-20`, `#L12`, `#L12-L20`.
final RegExp _line = RegExp(r'(?::(\d+)(?:[:-]\d+)?|#L(\d+)(?:-L?\d+)?)$');

({String target, int? line}) _splitLine(String href) {
  final match = _line.firstMatch(href);
  if (match == null) return (target: href, line: null);
  final line = int.tryParse(match.group(1) ?? match.group(2)!);
  return (target: href.substring(0, match.start), line: line == null || line < 1 ? null : line);
}

final RegExp _path = RegExp(r'^[\w@.+/-]+$');

/// Whether the inline code [code] reads as the path of a text file: with a folder in front or a
/// line behind it, as a name alone may be anything.
bool isFilePath(String code) {
  final (:target, line: _) = _splitLine(code);
  if (!_path.hasMatch(target) || codeLanguageOf(target) == 'plaintext') return false;
  return target.contains('/') || target.length < code.length;
}
