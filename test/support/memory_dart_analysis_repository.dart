import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';

/// [IDartAnalysisRepository] in memory: every call lands in [calls], completions come from
/// [onComplete], and the test pushes [push] diagnostics and [pushLabels] labels, and sets [status].
final class MemoryDartAnalysisRepository implements IDartAnalysisRepository {
  /// Creates the repository.
  MemoryDartAnalysisRepository({this.onComplete, this.onResolve});

  /// Answers [complete]; empty when `null`.
  FutureOr<List<DartCompletion>> Function(String path, String text, LspPosition position)?
  onComplete;

  /// Whether [complete] marks its answer as incomplete.
  bool incomplete = false;

  /// Answers [signature]; `null` when not set.
  FutureOr<DartSignature?> Function(String path, String text, LspPosition position)? onSignature;

  /// Answers [resolve]; the item itself when `null`.
  FutureOr<DartCompletion> Function(DartCompletion completion)? onResolve;

  /// Answers [hover]; `null` when not set.
  FutureOr<DartHover?> Function(String path, String text, LspPosition position)? onHover;

  /// Answers [definition]; empty when not set, `null` for a search that did not finish.
  FutureOr<List<LspLocation>?> Function(String path, String text, LspPosition position)?
  onDefinition;

  /// Answers [typeDefinition]; empty when not set, `null` for a search that did not finish.
  FutureOr<List<LspLocation>?> Function(String path, String text, LspPosition position)?
  onTypeDefinition;

  /// Answers [references]; empty when not set, `null` for a search that did not finish.
  FutureOr<List<LspLocation>?> Function(String path, String text, LspPosition position)?
  onReferences;

  /// Answers [prepareRename]; no name and no reason when not set, `null` for a request that failed.
  FutureOr<DartRenameStart?> Function(String path, String text, LspPosition position)?
  onPrepareRename;

  /// Answers [rename]; neither edit nor reason when not set, `null` for a search that did not
  /// finish.
  FutureOr<DartRenameAnswer?> Function(
    String path,
    String text,
    LspPosition position,
    String newName,
  )?
  onRename;

  /// Answers [importsFor]; `null`, as without a server or for a request that failed, when not set.
  FutureOr<DartProjectEdit?> Function(String from, String to)? onImportsFor;

  /// Answers [overridden]; nothing above when not set or for `null`.
  FutureOr<LspLocation?> Function(String path, LspPosition position)? onOverridden;

  /// Whether [overridden] fails from its next answer on.
  bool overriddenFails = false;

  /// Answers [documentSymbols]; empty when not set.
  FutureOr<List<DartSymbol>> Function(String path, String text)? onDocumentSymbols;

  /// Answers [format]; `null` when not set.
  FutureOr<List<LspTextEdit>?> Function(String path, String text)? onFormat;

  /// Answers [codeActions]; empty when not set, `null` for a request that failed.
  FutureOr<List<DartCodeAction>?> Function(
    String path,
    String text,
    LspRange range,
    bool fixesOnly,
  )?
  onCodeActions;

  /// Answers [perform]; neither edit nor message when not set, `null` for a command that failed.
  FutureOr<DartActionResult?> Function(String path, String text, DartActionCommand command)?
  onPerform;

  /// `open`, `change`, `close`, `complete` and `signature` calls in order, with their path and
  /// text.
  final List<(String, String, String?)> calls = <(String, String, String?)>[];

  /// The caret of every [complete], in order.
  final List<LspPosition> positions = <LspPosition>[];

  /// `sleep` and `wake` calls in order.
  final List<String> rests = <String>[];

  /// How often [restart] was called.
  int restarts = 0;

  /// Whether [dispose] was called.
  bool disposed = false;

  final StreamController<DartFileDiagnostics> _diagnostics =
      StreamController<DartFileDiagnostics>.broadcast();

  final StreamController<Set<String>> _analyzed = StreamController<Set<String>>.broadcast();

  final StreamController<DartFileLabels> _labels = StreamController<DartFileLabels>.broadcast();

  @override
  final ValueNotifier<DartAnalysisStatus> status = ValueNotifier<DartAnalysisStatus>(
    const DartAnalysisStatus.ready(),
  );

  /// Publishes [diagnostics] as the server would.
  void push(DartFileDiagnostics diagnostics) => _diagnostics.add(diagnostics);

  /// Publishes [labels] as the server would.
  void pushLabels(DartFileLabels labels) => _labels.add(labels);

  /// Ends the first analysis of a server that reported on [paths].
  void endFirstAnalysis(Set<String> paths) => _analyzed.add(paths);

  @override
  void open(String path, String text) => calls.add(('open', path, text));

  @override
  void change(String path, String text) => calls.add(('change', path, text));

  @override
  void close(String path) => calls.add(('close', path, null));

  @override
  Future<DartCompletionAnswer> complete(String path, String text, LspPosition position) async {
    calls.add(('complete', path, text));
    positions.add(position);
    final items = await onComplete?.call(path, text, position) ?? const <DartCompletion>[];
    return (items: items, incomplete: incomplete);
  }

  @override
  Future<DartSignature?> signature(String path, String text, LspPosition position) async {
    calls.add(('signature', path, text));
    return await onSignature?.call(path, text, position);
  }

  @override
  Future<DartCompletion> resolve(DartCompletion completion) async =>
      await onResolve?.call(completion) ?? completion;

  @override
  Future<DartHover?> hover(String path, String text, LspPosition position) async =>
      await onHover?.call(path, text, position);

  @override
  Future<List<LspLocation>?> definition(String path, String text, LspPosition position) =>
      _locate(onDefinition, path, text, position);

  @override
  Future<List<LspLocation>?> typeDefinition(String path, String text, LspPosition position) =>
      _locate(onTypeDefinition, path, text, position);

  @override
  Future<List<LspLocation>?> references(String path, String text, LspPosition position) =>
      _locate(onReferences, path, text, position);

  static Future<List<LspLocation>?> _locate(
    FutureOr<List<LspLocation>?> Function(String path, String text, LspPosition position)? answer,
    String path,
    String text,
    LspPosition position,
  ) async => answer == null ? const <LspLocation>[] : await answer(path, text, position);

  @override
  Future<DartRenameStart?> prepareRename(String path, String text, LspPosition position) async =>
      onPrepareRename == null
      ? (target: null, message: null)
      : await onPrepareRename!(path, text, position);

  @override
  Future<DartRenameAnswer?> rename(
    String path,
    String text,
    LspPosition position,
    String newName,
  ) async => onRename == null
      ? (edit: null, message: null)
      : await onRename!(path, text, position, newName);

  @override
  Future<DartProjectEdit?> importsFor({required String from, required String to}) async =>
      await onImportsFor?.call(from, to);

  @override
  Future<DartOverridden?> overridden(String path, LspPosition position) async {
    final place = await onOverridden?.call(path, position);
    return overriddenFails ? null : (place: place);
  }

  @override
  Future<List<DartSymbol>> documentSymbols(String path, String text) async =>
      await onDocumentSymbols?.call(path, text) ?? const <DartSymbol>[];

  @override
  Future<List<LspTextEdit>?> format(String path, String text) async =>
      await onFormat?.call(path, text);

  @override
  Future<List<DartCodeAction>?> codeActions(
    String path,
    String text,
    LspRange range, {
    bool fixesOnly = false,
  }) async => onCodeActions == null
      ? const <DartCodeAction>[]
      : await onCodeActions!(path, text, range, fixesOnly);

  @override
  Future<DartActionResult?> perform(String path, String text, DartActionCommand command) async =>
      onPerform == null ? (edit: null, message: null) : await onPerform!(path, text, command);

  @override
  Stream<DartFileDiagnostics> get diagnostics => _diagnostics.stream;

  @override
  Stream<DartFileLabels> get labels => _labels.stream;

  @override
  Stream<Set<String>> get analyzed => _analyzed.stream;

  @override
  Future<void> sleep() async => rests.add('sleep');

  @override
  void wake() => rests.add('wake');

  @override
  Future<void> restart() async => restarts++;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _diagnostics.close();
    await _analyzed.close();
    await _labels.close();
  }
}
