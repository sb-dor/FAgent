import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:meta/meta.dart';

export 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';

/// One edit of an action; [isSnippet]: its text has places to fill in.
typedef DartActionEdit = ({LspTextEdit edit, bool isSnippet});

/// The groups of the menu, in their order.
enum DartActionGroup {
  /// Fixes of a diagnostic.
  fix,

  /// Changes of the code at the caret (refactorings).
  change,

  /// Actions on the whole file.
  file,
}

/// What an action asks a name for.
enum DartExtraction {
  /// A method or function.
  method,

  /// A local variable.
  localVariable,

  /// A widget.
  widget,
}

/// [edit] when the server sent one, else [message], its reason.
typedef DartActionResult = ({DartWorkspaceEdit? edit, String? message});

/// {@template dart_workspace_edit}
/// The changes the server wants made, as it sent them: they may name several files.
/// {@endtemplate}
@immutable
final class DartWorkspaceEdit {
  const DartWorkspaceEdit._(this._changes);

  /// Parses a `WorkspaceEdit` (`documentChanges`, or a `changes` map); `null` when malformed.
  static DartWorkspaceEdit? fromJson(Object? json) {
    final entries = switch (json) {
      {'documentChanges': final List<Object?> entries} => entries,
      {'changes': final Map<String, Object?> files} => <Object?>[
        for (final MapEntry(:key, :value) in files.entries)
          <String, Object?>{
            'textDocument': <String, Object?>{'uri': key},
            'edits': value,
          },
      ],
      _ => null,
    };
    if (entries == null) return null;
    final changes = <_Change>[];
    for (final entry in entries) {
      switch (entry) {
        // Creating, renaming or deleting a file.
        case {'kind': String()}:
          changes.add((uri: null, edits: const <DartActionEdit>[]));
        case {'textDocument': {'uri': final String uri}, 'edits': final List<Object?> list}:
          final edits = <DartActionEdit>[
            for (final edit in list)
              if (LspTextEdit.fromJson(edit) case final parsed?)
                (edit: parsed, isSnippet: edit is Map && edit['insertTextFormat'] == 2),
          ];
          if (edits.length != list.length) return null;
          changes.add((uri: uri, edits: edits));
        default:
          return null;
      }
    }
    return DartWorkspaceEdit._(changes);
  }

  final List<_Change> _changes;

  /// The edits of [path]; `null` when anything but [path] changes, or [path] is listed twice (the
  /// ranges of the second entry would be those of the text the first one makes).
  List<DartActionEdit>? editsOf(String path) {
    if (_changes.isEmpty) return const <DartActionEdit>[];
    if (_changes case [(:final uri?, :final edits)]) {
      if (_pathOf(uri) == path) return edits;
    }
    return null;
  }

  static String? _pathOf(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null || !parsed.isScheme('file')) return null;
    try {
      return parsed.toFilePath();
    } on Object {
      // A host, a fragment or bytes that are not UTF-8: no file of this machine.
      return null;
    }
  }
}

/// The edits of one file; [uri] is `null` for an operation on a file itself.
typedef _Change = ({String? uri, List<DartActionEdit> edits});

/// {@template dart_code_action}
/// One entry of the menu of fixes and changes.
/// {@endtemplate}
@immutable
final class DartCodeAction {
  /// {@macro dart_code_action}
  const DartCodeAction({
    required this.title,
    required this.group,
    this.isIgnore = false,
    this.edit,
    this.command,
  });

  /// Parses an LSP `CodeAction`; `null` for what is never listed: a command this app does not
  /// run, "Sort Members", a malformed edit.
  static DartCodeAction? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'];
    final kind = '${json['kind'] ?? ''}';
    if (title is! String || _isKind(kind, 'source.sortMembers')) return null;
    final run = json['command'];
    DartWorkspaceEdit? edit;
    DartActionCommand? command;
    if (json['edit'] case final Object editJson) {
      // The command next to an edit is telemetry; any other would be half of the action.
      if (run != null && !(run is Map && run['command'] == 'dart.logAction')) return null;
      edit = DartWorkspaceEdit.fromJson(editJson);
      if (edit == null) return null;
    } else {
      command = DartActionCommand._listed(run);
      if (command == null) return null;
    }
    return DartCodeAction(
      title: title,
      group: _isKind(kind, 'quickfix')
          ? DartActionGroup.fix
          : _isKind(kind, 'source')
          ? DartActionGroup.file
          : DartActionGroup.change,
      isIgnore: _isKind(kind, 'quickfix.ignore'),
      edit: edit,
      command: command,
    );
  }

  /// Whether [kind] is [parent] or one of its sub-kinds.
  static bool _isKind(String kind, String parent) => kind == parent || kind.startsWith('$parent.');

  /// What the menu shows.
  final String title;

  /// Where the menu shows it.
  final DartActionGroup group;

  /// An "Ignore …" comment rather than a fix.
  final bool isIgnore;

  /// What it changes; `null` when a [command] has to be run for that.
  final DartWorkspaceEdit? edit;

  /// What to run; `null` when there is an [edit].
  final DartActionCommand? command;

  /// What it needs a name for; `null` when it needs none.
  DartExtraction? get extraction => switch (command) {
    DartActionCommand(name: 'refactor.perform', arguments: ['EXTRACT_METHOD', ...]) =>
      DartExtraction.method,
    DartActionCommand(name: 'refactor.perform', arguments: ['EXTRACT_LOCAL_VARIABLE', ...]) =>
      DartExtraction.localVariable,
    DartActionCommand(name: 'refactor.perform', arguments: ['EXTRACT_WIDGET', ...]) =>
      DartExtraction.widget,
    _ => null,
  };

  @override
  String toString() => 'DartCodeAction($title, ${group.name})';
}

/// {@template dart_action_command}
/// A command of the server that answers with an edit.
/// {@endtemplate}
@immutable
final class DartActionCommand {
  /// {@macro dart_action_command}
  const DartActionCommand(this.name, this.arguments);

  /// The command of an action when this app runs it, else `null`.
  static DartActionCommand? _listed(Object? json) {
    if (json is! Map) return null;
    final arguments = switch (json['arguments']) {
      final List<Object?> list => list,
      _ => const <Object?>[],
    };
    return switch (json['command']) {
      final String name when name == 'dart.edit.organizeImports' || name == 'dart.edit.fixAll' =>
        DartActionCommand(name, arguments),
      // [kind, path, version, offset, length, options]
      'refactor.perform' => switch (arguments) {
        [
          'EXTRACT_METHOD' ||
              'EXTRACT_LOCAL_VARIABLE' ||
              'EXTRACT_WIDGET' ||
              'INLINE_LOCAL_VARIABLE',
          _,
          _,
          _,
          _,
          _,
        ] =>
          DartActionCommand('refactor.perform', arguments),
        _ => null,
      },
      _ => null,
    };
  }

  /// The command's name.
  final String name;

  /// Its arguments as decoded JSON.
  final List<Object?> arguments;

  /// This command with the options `{name: …}` in place of the last argument.
  DartActionCommand named(String name) => DartActionCommand(this.name, <Object?>[
    ...arguments.take(arguments.length - 1),
    <String, Object?>{'name': name},
  ]);

  @override
  String toString() => 'DartActionCommand($name)';
}
