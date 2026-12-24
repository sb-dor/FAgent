import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:re_editor/re_editor.dart';

/// Why nothing opened or changed.
enum CodeActionsNotice {
  /// There is nothing to change.
  nothing,

  /// The server did not finish, or answered with an error.
  failed,

  /// The change also touches other files.
  otherFiles,

  /// The analysis is not running yet.
  starting,

  /// There is no analysis.
  unavailable,
}

/// What a choice led to: the [edits] for the text as it is now, a [notice], or the server's
/// [message], its reason when no name was asked for. Everything empty: the menu waits for a name,
/// or the choice was dropped.
typedef CodeActionsOutcome = ({
  List<DartActionEdit> edits,
  CodeActionsNotice? notice,
  String? message,
});

/// Why a name cannot be used: the server's words ([message]), or the name of a widget the file has
/// already ([taken]).
typedef CodeNameError = ({String? message, String? taken});

/// Where the caret rests: the text, the index of its line there and what the analysis says about
/// the file. The text and the list are the same only as the same objects.
typedef _Place = ({CodeLines lines, int index, List<DartDiagnostic> diagnostics});

/// {@template code_actions_controller}
/// The menu of fixes and changes of one Dart tab: [show] asks the analysis what it offers at the
/// caret or for the selection, [choose] and [submitName] give the edits of a row, which the caller
/// applies at once. The menu is [open] when there are rows, or once the answer takes longer than
/// [searchingAfter]. Any change of the text or the selection closes it; an answer that arrives
/// after one, after [dismiss] or after another [show] is dropped.
///
/// The light bulb, [bulb], goes its own way: neither the menu nor its questions touch it.
/// {@endtemplate}
final class CodeActionsController extends ChangeNotifier {
  /// {@macro code_actions_controller}
  CodeActionsController({required this._document, required this._analysis}) {
    _editing.addListener(_onEditing);
    _document.diagnostics.addListener(_onPlace);
    _analyses = _analysis.analyzed.listen((_) => _onAnalyzed());
    _rest();
  }

  final CodeDocument _document;
  final IDartAnalysisRepository _analysis;

  /// How long [show] goes without an answer before the menu opens as [searching].
  static const Duration searchingAfter = Duration(milliseconds: 300);

  /// How long the caret rests on a line before [bulb] can be about it.
  static const Duration bulbAfter = Duration(milliseconds: 300);

  static const CodeActionsOutcome _none = (edits: <DartActionEdit>[], notice: null, message: null);

  CodeLineEditingController get _editing => _document.editing;

  /// Whether the menu shows.
  bool get open => _open;
  bool _open = false;

  /// Whether something [show] or [choose] asked for is on its way and the menu is not open.
  bool get asking => _isCurrent != null && !_open;

  /// Whether the open menu still waits for its rows.
  bool get searching => _searching;
  bool _searching = false;

  /// Everything the menu offers, in the order of the groups.
  List<DartCodeAction> _actions = const <DartCodeAction>[];

  /// The actions the filter leaves, in the order of the groups.
  List<DartCodeAction> get rows => _rows;
  List<DartCodeAction> _rows = const <DartCodeAction>[];
  String _query = '';

  /// The highlighted one of the [rows].
  int get highlighted => _highlighted;
  int _highlighted = 0;

  /// What the menu asks a name for; `null` while it shows the [rows].
  DartExtraction? get naming => _extracting?.extraction;

  /// The action that waits for a name.
  DartCodeAction? _extracting;

  /// The name to begin with; empty when none is asked for.
  String get suggestedName => switch (naming) {
    DartExtraction.widget => 'NewWidget',
    DartExtraction.method => 'newMethod',
    DartExtraction.localVariable => 'value',
    null => '',
  };

  /// Why the last name cannot be used; `null` before the first one.
  CodeNameError? get nameError => _nameError;
  CodeNameError? _nameError;

  /// Whether the answer to a name is on its way.
  bool _checking = false;

  /// Grows with every request and everything that makes one stale; an older answer is dropped.
  int _asks = 0;

  /// Whether the newest request, its menu or the choice made in it is still wanted; `null` when
  /// there is none.
  bool Function()? _isCurrent;
  Timer? _slow;

  /// Asks what can be done at the caret or with the selection and opens the menu. Returns why it
  /// did not open; `null` when it did, or when the answer was dropped.
  Future<CodeActionsNotice?> show() async {
    dismiss();
    final ask = _asks;
    final isSameCode = _rememberCode();
    bool current() => ask == _asks && isSameCode();
    _isCurrent = current;
    _slow = Timer(searchingAfter, () {
      _open = _searching = true;
      notifyListeners();
    });
    final actions = await _ask(_range);
    if (!current()) return null;
    if (actions == null || actions.isEmpty) {
      dismiss();
      return actions == null ? CodeActionsNotice.failed : _noticeOfNothing;
    }
    _slow?.cancel();
    _open = true;
    _searching = false;
    _actions = actions;
    _rows = _matches();
    notifyListeners();
    return null;
  }

  /// Tells, whenever it is called, if the text and the selection are still what they are now.
  bool Function() _rememberCode() {
    final lines = _editing.codeLines;
    final selection = _editing.selection;
    return () => identical(lines, _editing.codeLines) && selection == _editing.selection;
  }

  /// What the server offers for [range] and can change in this file alone, only the fixes with
  /// [fixesOnly], in the order of the groups, "Ignore …" after the other fixes; `null` when it did
  /// not answer.
  Future<List<DartCodeAction>?> _ask(LspRange range, {bool fixesOnly = false}) async {
    final path = _document.path;
    final answer = await _analysis.codeActions(path, _editing.text, range, fixesOnly: fixesOnly);
    return answer == null
        ? null
        : <DartCodeAction>[
            for (final group in DartActionGroup.values)
              for (final isIgnore in const <bool>[false, true])
                for (final action in answer)
                  if (action.group == group &&
                      action.isIgnore == isIgnore &&
                      (action.command != null || action.edit?.editsOf(path) != null))
                    action,
          ];
  }

  /// The selection in document lines, its start first.
  LspRange get _range {
    final selection = _editing.selection;
    LspPosition at(int index, int offset) =>
        LspPosition(line: _editing.codeLines.index2lineIndex(index), character: offset);
    return LspRange(
      start: at(selection.startIndex, selection.startOffset),
      end: at(selection.endIndex, selection.endOffset),
    );
  }

  /// An empty answer is also what the analysis gives without a server.
  CodeActionsNotice get _noticeOfNothing => switch (_analysis.status.value) {
    DartAnalysis$IdleState() || DartAnalysis$StartingState() => CodeActionsNotice.starting,
    DartAnalysis$UnavailableState() => CodeActionsNotice.unavailable,
    DartAnalysis$ReadyState() || DartAnalysis$AnalyzingState() => CodeActionsNotice.nothing,
  };

  /// Leaves the rows whose title has every part of [query] (split at spaces), case-insensitively,
  /// and highlights the first one when that changes them.
  void filter(String query) {
    if (!_open || _extracting != null) return;
    _query = query;
    final rows = _matches();
    if (listEquals(rows, _rows)) return;
    _rows = rows;
    _highlighted = 0;
    notifyListeners();
  }

  List<DartCodeAction> _matches() {
    final parts = _query.toLowerCase().split(' ');
    return <DartCodeAction>[
      for (final action in _actions)
        if (action.title.toLowerCase() case final title when parts.every(title.contains)) action,
    ];
  }

  /// Moves the highlight by [step], around the ends.
  void move(int step) {
    if (_rows.isEmpty || _extracting != null) return;
    _highlighted = (_highlighted + step) % _rows.length;
    notifyListeners();
  }

  /// Chooses [row], the highlighted one when `null`. An extraction turns the menu into a field for
  /// its name; anything else closes the menu and gives what it changes.
  Future<CodeActionsOutcome> choose([int? row]) async {
    final index = row ?? _highlighted;
    final current = _isCurrent;
    if (_extracting != null || index >= _rows.length || current == null || !current()) return _none;
    final action = _rows[index];
    if (action.extraction != null) {
      _extracting = action;
      notifyListeners();
      return _none;
    }
    final command = action.command;
    if (command == null) return _dismissWith((edit: action.edit, message: null));
    final text = _editing.text;
    // Not [dismiss], which would drop this choice.
    _close();
    if (!current()) return _none;
    final result = await _analysis.perform(_document.path, text, command);
    if (!current()) return _none;
    _drop();
    return _outcomeOf(result);
  }

  /// Extracts under [name] and closes the menu. A name that cannot be used leaves it open with a
  /// [nameError]. Does nothing while another name is checked.
  Future<CodeActionsOutcome> submitName(String name) async {
    final command = _extracting?.command;
    final current = _isCurrent;
    if (command == null || _checking || current == null || !current()) return _none;
    final text = _editing.text;
    final trimmed = name.trim();
    _checking = true;
    // The server checks the other names itself, and says why an empty one is wrong.
    if (naming == DartExtraction.widget && trimmed.isNotEmpty) {
      final symbols = await _analysis.documentSymbols(_document.path, text);
      if (!current()) return _none;
      if (symbols.any((symbol) => symbol.name == trimmed)) {
        return _refuse((message: null, taken: trimmed));
      }
    }
    final result = await _analysis.perform(_document.path, text, command.named(trimmed));
    if (!current()) return _none;
    if (result case (edit: null, :final message?)) return _refuse((message: message, taken: null));
    return _dismissWith(result);
  }

  /// Closes the menu and gives the outcome of [result], unless a listener that hears of it changes
  /// the code: the edits are for the code before.
  CodeActionsOutcome _dismissWith(DartActionResult? result) {
    final isSameCode = _rememberCode();
    dismiss();
    return isSameCode() ? _outcomeOf(result) : _none;
  }

  CodeActionsOutcome _refuse(CodeNameError error) {
    _checking = false;
    _nameError = error;
    notifyListeners();
    return _none;
  }

  /// What the caller gets for the [result] of a choice that is still wanted.
  CodeActionsOutcome _outcomeOf(DartActionResult? result) {
    CodeActionsOutcome because(CodeActionsNotice notice) =>
        (edits: const <DartActionEdit>[], notice: notice, message: null);
    if (result == null) return because(CodeActionsNotice.failed);
    final (:edit, :message) = result;
    if (edit == null) {
      return message == null
          ? because(_noticeOfNothing)
          : (edits: const <DartActionEdit>[], notice: null, message: message);
    }
    final edits = edit.editsOf(_document.path);
    if (edits == null) return because(CodeActionsNotice.otherFiles);
    if (edits.isEmpty) return because(CodeActionsNotice.nothing);
    return (edits: edits, notice: null, message: null);
  }

  /// Closes the menu and drops what is on its way: the rows, or the answer to a choice.
  void dismiss() {
    _drop();
    _close();
  }

  void _drop() {
    _asks++;
    _isCurrent = null;
    _slow?.cancel();
  }

  void _close() {
    if (!_open) return;
    _open = false;
    _searching = false;
    _actions = const <DartCodeAction>[];
    _rows = const <DartCodeAction>[];
    _query = '';
    _highlighted = 0;
    _extracting = null;
    _nameError = null;
    _checking = false;
    notifyListeners();
  }

  /// The document line of the caret when there is something to fix, other than with "Ignore …";
  /// `null` for none. Known once the caret rests for [bulbAfter] on a line with a diagnostic.
  ValueListenable<int?> get bulb => _bulb;
  final ValueNotifier<int?> _bulb = ValueNotifier<int?>(null);
  Timer? _resting;

  /// Where the caret is.
  late _Place _place = _currentPlace;

  /// The document lines the server was asked about, and whether there is a fix; `null` until it
  /// answers. For one text and one list of diagnostics: any other begins a new map, which also
  /// drops what is on its way. A fold counts as another text, so a line can be asked about once
  /// more after it.
  Map<int, bool?> _fixable = <int, bool?>{};

  late final StreamSubscription<Set<String>> _analyses;

  _Place get _currentPlace => (
    lines: _editing.codeLines,
    index: _editing.selection.extentIndex,
    diagnostics: _document.diagnostics.value,
  );

  /// The caret, the text or the diagnostics changed. Runs for every key, so whether the line has a
  /// diagnostic is only looked up once the caret rests.
  void _onPlace() {
    final before = _place;
    final place = _place = _currentPlace;
    if (!identical(place.lines, before.lines) ||
        !identical(place.diagnostics, before.diagnostics)) {
      _fixable = <int, bool?>{};
    } else if (place.index == before.index) {
      // Along the line: what is known about it stays.
      if (_resting?.isActive ?? false) _rest();
      return;
    }
    _bulb.value = null;
    _rest();
  }

  void _rest() {
    _resting?.cancel();
    if (_place.diagnostics.isEmpty) return;
    _resting = Timer(bulbAfter, () => _light().ignore());
  }

  /// A server ended its first analysis. Until then it may have known of no fix, or was not there to
  /// be asked, and the same diagnostics as before tell nothing new.
  void _onAnalyzed() {
    _fixable = <int, bool?>{
      for (final MapEntry(key: line, value: fixable) in _fixable.entries)
        if (fixable ?? false) line: true,
    };
    if (_bulb.value == null) _rest();
  }

  /// Lights the bulb when there is a fix where the caret rests. A line is asked about once, unless
  /// the server did not answer.
  Future<void> _light() async {
    final place = _place;
    final line = place.lines.index2lineIndex(place.index);
    final isReported = place.diagnostics.any(
      (diagnostic) => diagnostic.range.start.line <= line && line <= diagnostic.range.end.line,
    );
    if (!isReported) return;
    final known = _fixable;
    if (known.containsKey(line)) {
      if (known[line] ?? false) _bulb.value = line;
      return;
    }
    // Without a server there is no answer to remember; [_onAnalyzed] comes back to it.
    if (_noticeOfNothing != CodeActionsNotice.nothing) return;
    known[line] = null;
    final caret = LspPosition(line: line, character: _editing.selection.extentOffset);
    final fixes = await _ask(LspRange(start: caret, end: caret), fixesOnly: true);
    if (!identical(known, _fixable)) return;
    if (fixes == null) {
      known.remove(line);
      return;
    }
    final fixable = known[line] = fixes.any((fix) => !fix.isIgnore);
    // A caret that came back has to rest again.
    if (fixable && _place.index == place.index && !_resting!.isActive) _bulb.value = line;
  }

  void _onEditing() {
    _onPlace();
    // Typing, a click, a fold, a reload: the menu and any answer on the way are of another text.
    if (_isCurrent case final current? when !current()) dismiss();
  }

  @override
  void dispose() {
    _drop();
    _open = false;
    _editing.removeListener(_onEditing);
    _document.diagnostics.removeListener(_onPlace);
    _analyses.cancel().ignore();
    _resting?.cancel();
    _fixable = <int, bool?>{};
    _bulb.dispose();
    super.dispose();
  }
}
