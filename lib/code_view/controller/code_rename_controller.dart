import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/generated_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/caret_surroundings.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/dart_names.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// Why nothing opened or changed.
enum CodeRenameNotice {
  /// There is nothing to rename, or the code would not compile after it.
  nothing,

  /// The file is only shown to read.
  readOnly,

  /// The name is declared in a file that a generator writes.
  generated,

  /// The server did not finish, or answered with an error.
  failed,

  /// The analysis is not running yet.
  starting,

  /// There is no analysis.
  unavailable,

  /// The files of the project kept changing, or are not those the server answered for: there is no
  /// `RenamePlan`.
  changed,
}

/// The name in the field: its place in the document, where the server is asked to rename it, and
/// where it is declared.
typedef _Target = ({LspRange range, String name, LspPosition asked, LspLocation declaration});

/// {@template code_rename_controller}
/// The field over a name of one Dart tab, and the search for what a new name changes: [show] opens
/// it for the name at the caret, [submit] asks the server. Nothing is changed here.
///
/// Any change of the text or the caret closes the field; an answer that arrives after one, after
/// [dismiss] or after another [show] is dropped.
/// {@endtemplate}
final class CodeRenameController extends ChangeNotifier {
  /// {@macro code_rename_controller}
  ///
  /// [root] is the project's folder; only what is declared in it can be renamed. The server is asked
  /// once the project's files [disk] rest. [textOf] gives the text of another file now, `null` when
  /// it cannot be read.
  CodeRenameController({
    required this._document,
    required this._analysis,
    this._root,
    this._disk,
    this._textOf,
  }) {
    _editing.addListener(_onEditing);
  }

  final CodeDocument _document;
  final IDartAnalysisRepository _analysis;
  final String? _root;
  final DiskRest? _disk;
  final Future<String?> Function(String path)? _textOf;

  /// How often [submit] asks the server at most, when files change while it searches.
  static const int maxSearches = 3;

  /// How long an answer takes before it is [searching].
  static const Duration searchingAfter = Duration(milliseconds: 300);

  static const ({CodeRenameNotice? notice, String? message}) _silent = (
    notice: null,
    message: null,
  );

  CodeLineEditingController get _editing => _document.editing;

  _Target? _target;

  /// Whether the field shows.
  bool get open => _target != null;

  /// The name under the field, in document lines; `null` while it is closed. For a constructor
  /// without a name it is that of the class, above the caret.
  LspRange? get range => _target?.range;

  /// The name to begin with; empty while the field is closed.
  String get name => _target?.name ?? '';

  /// Whether something the user asked for is on its way with no field open: the field itself, or
  /// what [prepare] makes of the name. What was dropped is not, even before its answer is there.
  bool get asking => _waiting && !open;

  /// Whether what is [asking] is [prepare]: the name was sent already.
  bool get preparing => _preparing;
  bool _preparing = false;

  /// Whether the user has waited longer than [searchingAfter], with the field open or [asking].
  bool get searching => _searching;
  bool _searching = false;

  /// Why the last name cannot be used, in the server's words; `null` before the first one and while
  /// another one is checked.
  String? get error => _error;
  String? _error;

  /// Whether an answer the user still wants is on its way.
  bool _waiting = false;
  Timer? _slow;

  void _wait() {
    _waiting = true;
    _slow = Timer(searchingAfter, () {
      _searching = true;
      notifyListeners();
    });
  }

  void _endWait() {
    _slow?.cancel();
    _waiting = _searching = _preparing = false;
  }

  /// Grows with every [show] and everything that makes one stale; an older answer is dropped.
  int _asks = 0;

  /// Whether the newest [show], its field or the rename found with it is still wanted; `null` when
  /// there is none.
  bool Function()? _isCurrent;

  /// Opens the field for the name at the caret. Returns what to say when it did not open: a notice,
  /// or the server's reason as `message`; both are `null` when it did, or when the answer was
  /// dropped.
  Future<({CodeRenameNotice? notice, String? message})> show() async {
    dismiss();
    if (_document.readOnly) return (notice: CodeRenameNotice.readOnly, message: null);
    final current = _isCurrent = _rememberCode();
    _wait();
    final path = _document.path;
    final text = _editing.text;
    final caret = LspPosition(line: _editing.caretLine, character: _editing.selection.extentOffset);
    final (start, declarations) = await (
      _analysis.prepareRename(path, text, caret),
      _analysis.definition(path, text, caret),
    ).wait;
    if (!current()) return _silent;
    if (start == null) return _refuse(CodeRenameNotice.failed);
    final (target: place, :message) = start;
    if (place == null) return _refuse(message == null ? _noticeOfNothing : null, message);
    if (declarations == null) return _refuse(CodeRenameNotice.failed);

    var target = (
      range: place.range,
      name: place.name,
      asked: caret,
      // The server knows no definition of the variable in `for (final item in items)`.
      declaration: declarations.firstOrNull ?? LspLocation(path: path, range: place.range),
    );
    if (place.name.isEmpty) {
      final symbols = await _analysis.documentSymbols(path, text);
      if (!current()) return _silent;
      final named = _classOf(place.range, symbols);
      if (named == null) return _refuse(_noticeOfNothing);
      final range = named.selectionRange;
      target = (
        range: range,
        name: named.name,
        asked: range.start,
        declaration: LspLocation(path: path, range: range),
      );
    }
    final declaredIn = target.declaration.path;
    // The server renames some names of Flutter all the same, in the project only: `super.key`.
    if (_root != null && !p.isWithin(_root, declaredIn)) return _refuse(CodeRenameNotice.nothing);
    final isNamedSuper = await _isNamedSuper(target.range, target.declaration);
    if (!current()) return _silent;
    if (isNamedSuper) return _refuse(CodeRenameNotice.nothing);
    if (isGeneratedDartFile(declaredIn, root: _root)) {
      return _refuse(CodeRenameNotice.generated);
    }
    _endWait();
    _target = target;
    notifyListeners();
    return _silent;
  }

  /// Whether the name at [own] in this file, or its [declaration], is a parameter `{super.name}`. The
  /// server renames it without the parameter of the superclass it stands for, and the code does not
  /// compile. One by place, `(super.name)`, can have any name.
  Future<bool> _isNamedSuper(LspRange own, LspLocation declaration) async {
    final text = _editing.codeLines.asString(TextLineBreak.lf);
    if (isNamedSuperParameter(text, own.start)) return true;
    final LspLocation(:path, :range) = declaration;
    final declaring = path == _document.path ? text : await _textOf?.call(path);
    return declaring != null && isNamedSuperParameter(declaring, range.start);
  }

  /// Tells, whenever it is called, if the text and the caret are still what they are now and nobody
  /// asked for something else.
  bool Function() _rememberCode() {
    final ask = _asks;
    final lines = _editing.codeLines;
    final selection = _editing.selection;
    return () =>
        ask == _asks && identical(lines, _editing.codeLines) && selection == _editing.selection;
  }

  /// The class among [symbols] whose constructor without a name is declared at [constructor];
  /// `null` when no class is, as for the `new` of `Box.new`, which is in another class or in none.
  DartSymbol? _classOf(LspRange constructor, List<DartSymbol> symbols) {
    final LspRange(:start, :end) = constructor;
    final line = _editing.codeLines.lineIndex2Index(start.line);
    if (start.line != end.line || line.index < 0 || line.chunkIndex >= 0) return null;
    final written = _editing.codeLines[line.index].text.substring(start.character, end.character);
    return symbols
        .where(
          (symbol) =>
              symbol.kind == DartSymbolKind.classLike &&
              symbol.name == written &&
              comparePositions(symbol.range.start, start) <= 0 &&
              comparePositions(end, symbol.range.end) <= 0,
        )
        .firstOrNull;
  }

  /// An empty answer is also what the analysis gives without a server.
  CodeRenameNotice get _noticeOfNothing => switch (_analysis.status.value) {
    DartAnalysis$IdleState() || DartAnalysis$StartingState() => CodeRenameNotice.starting,
    DartAnalysis$UnavailableState() => CodeRenameNotice.unavailable,
    DartAnalysis$ReadyState() || DartAnalysis$AnalyzingState() => CodeRenameNotice.nothing,
  };

  ({CodeRenameNotice? notice, String? message}) _refuse(
    CodeRenameNotice? notice, [
    String? message,
  ]) {
    dismiss();
    return (notice: notice, message: message);
  }

  /// Asks what changes when the name becomes [newName], without the spaces around it. Closes the
  /// field and gives what was `found`, or a `notice` why nothing was.
  ///
  /// `null` when there is nothing to do or to say: the name cannot be used (the field stays open
  /// with the [error]), it is the old one (the field closes), another one is still checked, or the
  /// answer was dropped.
  Future<({CodeRenameFound? found, CodeRenameNotice? notice})?> submit(String newName) async {
    final target = _target;
    final current = _isCurrent;
    if (target == null || _waiting || current == null || !current()) return null;
    final name = newName.trim();
    if (name == target.name) {
      dismiss();
      return null;
    }
    _wait();
    if (_error != null) {
      _error = null;
      notifyListeners();
    }
    final (:answer, :settled, :diskChanges) = await _search(target.asked, name, current);
    if (!current()) return null;
    if (answer case (edit: null, :final message?)) {
      _endWait();
      _error = message;
      notifyListeners();
      return null;
    }
    // Not [dismiss], which would drop what was found.
    _close();
    // A listener that heard of it can have changed the code.
    if (!current()) return null;
    if (!settled) {
      _drop();
      return (found: null, notice: CodeRenameNotice.changed);
    }
    final edit = answer?.edit;
    if (edit == null || edit.files.values.every((edits) => edits.isEmpty)) {
      _drop();
      return (found: null, notice: answer == null ? CodeRenameNotice.failed : _noticeOfNothing);
    }
    return (
      found: (
        oldName: target.name,
        newName: name,
        declaration: target.declaration,
        edit: edit,
        isCurrent: current,
        diskChanges: diskChanges,
      ),
      notice: null,
    );
  }

  /// Lets [work] prepare what [submit] found, and is [asking] until it has: an edit, [dismiss] or
  /// another [show] drops it, and gives `null`. What was found stays current after it.
  Future<T?> prepare<T>(
    CodeRenameFound found,
    Future<T> Function(CodeRenameFound found) work,
  ) async {
    if (!found.isCurrent()) return null;
    _wait();
    _preparing = true;
    final result = await work(found).whenComplete(() {
      // Else the wait has ended, or is that of a newer [show].
      if (!found.isCurrent()) return;
      final shown = _searching;
      _endWait();
      if (shown) notifyListeners();
    });
    return found.isCurrent() ? result : null;
  }

  /// Asks the server to rename the name at [position] to [name] while the files on disk rest: else
  /// places can be missing in its answer. Not `settled` when they do not rest, or changed in every
  /// search, or the rename is not [current] any more. `diskChanges` is how often they had changed.
  Future<({DartRenameAnswer? answer, bool settled, int diskChanges})> _search(
    LspPosition position,
    String name,
    bool Function() current,
  ) async {
    // For all searches together.
    var patience = DiskRest.patience;
    for (var search = 0; search < maxSearches; search++) {
      if (_disk case final disk?) {
        final left = await disk.rested(patience);
        if (left == null || !current()) break;
        patience = left;
      }
      final before = _disk?.changes ?? 0;
      final answer = await _analysis.rename(_document.path, _editing.text, position, name);
      if (!current()) break;
      if ((_disk?.changes ?? 0) == before) {
        return (answer: answer, settled: true, diskChanges: before);
      }
    }
    return (answer: null, settled: false, diskChanges: 0);
  }

  /// Closes the field and drops what is on its way; a rename that [submit] found is not current any
  /// more.
  void dismiss() {
    _drop();
    _close();
  }

  void _drop() {
    _asks++;
    _isCurrent = null;
  }

  void _close() {
    if (!_forget()) return;
    notifyListeners();
  }

  /// Empties the field and ends the wait; `false` when neither could be seen.
  bool _forget() {
    final seen = open || _searching;
    _endWait();
    _target = null;
    _error = null;
    return seen;
  }

  void _onEditing() {
    if (_isCurrent case final current? when !current()) dismiss();
  }

  @override
  void dispose() {
    _drop();
    _forget();
    _editing.removeListener(_onEditing);
    super.dispose();
  }
}
