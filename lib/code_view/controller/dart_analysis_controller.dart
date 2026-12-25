import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_signature_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';

/// {@template dart_analysis_controller}
/// What the Code view's widgets use of a project's Dart analysis: its [status] and restart,
/// formatting a document, the completion and navigation controllers of a tab, Dart or
/// `pubspec.yaml`, and the parameter hints, the menu of fixes and changes and the rename of a Dart
/// tab.
/// {@endtemplate}
final class DartAnalysisController {
  /// {@macro dart_analysis_controller}
  DartAnalysisController({
    required this._repository,
    this._root,
    this._disk,
    this._textOf,
    this._snippets,
    this._builtinSnippets,
  });

  final IDartAnalysisRepository _repository;

  /// The project's folder.
  final String? _root;

  /// Whether the project's files rest, for the renames; `null`: they never change.
  final DiskRest? _disk;

  /// The text of a file of the project now, for the renames; `null` when it cannot be read.
  final Future<String?> Function(String path)? _textOf;

  /// The snippets of the completion lists; none when `null`.
  final ISnippetsRepository? _snippets;

  /// Whether the built-in snippets are offered; they are when `null`.
  final bool Function()? _builtinSnippets;

  /// What the analysis is doing.
  ValueListenable<DartAnalysisStatus> get status => _repository.status;

  /// Stops the server and starts it again with the open files.
  Future<void> restart() => _repository.restart();

  /// Formats the Dart text [document]; nothing changes when it cannot (see [formatDocument]).
  Future<void> format(CodeDocument document) async {
    await formatDocument(document, _repository);
  }

  /// The completion list of the tab [document], Dart or `pubspec.yaml`; the caller disposes it. The
  /// first one of a Dart file has the snippets read.
  DartCompletionController completionFor(CodeDocument document) {
    if (isDartFile(document.path)) _snippets?.load().ignore();
    return DartCompletionController(
      document: document,
      analysis: _repository,
      snippets: _snippets,
      builtinSnippets: _builtinSnippets,
    );
  }

  /// The parameter hints of the Dart tab [document]; the caller disposes it.
  CodeSignatureController signatureFor(CodeDocument document) =>
      CodeSignatureController(document: document, analysis: _repository);

  /// Hover, go to definition and find references of the tab [document], Dart or `pubspec.yaml`; the
  /// caller disposes it.
  CodeNavigationController navigationFor(CodeDocument document) =>
      CodeNavigationController(document: document, analysis: _repository);

  /// The menu of fixes and changes of the Dart tab [document]; the caller disposes it.
  CodeActionsController actionsFor(CodeDocument document) =>
      CodeActionsController(document: document, analysis: _repository);

  /// The field that renames a name of the Dart tab [document]; the caller disposes it.
  CodeRenameController renameFor(CodeDocument document) => CodeRenameController(
    document: document,
    analysis: _repository,
    root: _root,
    disk: _disk,
    textOf: _textOf,
  );
}
