import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/utils/reentry_guard.dart';
import 'package:flutter_code_agent/code_view/controller/action_edit.dart';
import 'package:flutter_code_agent/code_view/controller/caret_surroundings.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/completion_edit.dart';
import 'package:flutter_code_agent/code_view/controller/completion_merge.dart';
import 'package:flutter_code_agent/code_view/controller/completion_requests.dart';
import 'package:flutter_code_agent/code_view/controller/pubspec_requests.dart';
import 'package:flutter_code_agent/code_view/controller/pubspec_word.dart';
import 'package:flutter_code_agent/code_view/controller/snippet_session.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/snippet_variables.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:re_editor/re_editor.dart';

/// {@template dart_completion_controller}
/// The completion list of one tab, Dart or `pubspec.yaml`: it asks the analysis after a letter or
/// `.` (or on ⌃Space), merges the snippets into the answer, narrows both by the word before the
/// caret, and inserts the chosen entry, snippets and imports included. At a snippet's stop with
/// choices the list has the options instead.
///
/// In a `pubspec.yaml` there are no snippets, and [PubspecRequests] says when to ask.
/// {@endtemplate}
final class DartCompletionController extends ChangeNotifier {
  /// {@macro dart_completion_controller}
  ///
  /// [snippets] are offered with the built-in ones while [builtinSnippets] says so.
  DartCompletionController({
    required this._document,
    required this._analysis,
    this._snippets,
    bool Function()? builtinSnippets,
  }) : _builtinSnippets = builtinSnippets ?? _always {
    _remember();
    _editing.addListener(_onEditing);
    _requests = CompletionRequests(
      ask: _ask,
      status: _analysis.status,
      onAnswer: _onAnswer,
      onLate: _onLate,
    );
    if (isPubspec(_document.path)) {
      _pubspec = PubspecRequests(
        requests: _requests,
        word: _wordOfPubspec,
        complete: _completeAt,
        resolve: _analysis.resolve,
      );
    }
  }

  static bool _always() => true;

  final CodeDocument _document;
  final IDartAnalysisRepository _analysis;
  final ISnippetsRepository? _snippets;

  /// Whether the built-in snippets are offered (the app setting); the user's always are.
  final bool Function() _builtinSnippets;

  SnippetIndex? get _index => _snippets?.library.value.index(builtin: _builtinSnippets());

  late final CompletionRequests _requests;

  /// When a `pubspec.yaml` is asked about; `null` for a Dart file.
  PubspecRequests? _pubspec;

  CodeLineEditingController get _editing => _document.editing;

  /// The answer of the analysis for the word at [_answerPlace], all of it.
  List<DartCompletion> _answer = const <DartCompletion>[];
  ({int line, String before})? _answerPlace;

  /// What the list shows: [_answer] and the snippets for the word before the caret, or the options
  /// of a stop.
  List<DartCompletion> get items => _items;
  List<DartCompletion> _items = const <DartCompletion>[];

  /// The highlighted row.
  int get highlighted => _highlighted;
  int _highlighted = 0;

  /// The user chose the highlighted row with [move].
  bool _moved = false;

  /// [items] are the options of the active stop.
  bool _choosing = false;

  /// The list is shown.
  bool get open => _items.isNotEmpty;

  /// An answer that can open the list is on its way.
  bool get asking => _requests.pending || (_pubspec?.waiting ?? false);

  /// The snippet being filled in, if any.
  SnippetSession? get snippet => _snippet;
  SnippetSession? _snippet;

  /// The text the last edit left; a selection change leaves it as it is.
  late CodeLines _lines;

  /// What the last change left around the caret or the selection.
  late CaretSurroundings _around;

  /// Up while the controller or its snippet edits the text: that is not typing.
  final ReentryGuard _applying = ReentryGuard();
  bool _disposed = false;

  void _onEditing() {
    if (_applying.active || _disposed) return;
    // Before the snippet writes into a mirror on the same line.
    final typed = _editing.isTypedSince(_lines, _around);
    if (_snippet case final snippet?) {
      // A fold hides lines the snippet's offsets count: the session cannot follow it.
      if (_editing.codeLines.length != _editing.lineCount) snippet.end();
      switch (_document.appEdits) {
        case null:
          // It writes into the mirrors.
          _applying.run(snippet.onEdit);
        case []:
          // A reload: the text is the file's, and nothing may be written into it.
          snippet.end();
        case final edits:
          snippet.onAppEdits(edits);
      }
      if (!snippet.active) _snippet = null;
    }
    // A fold, by the user or the editor itself, or an edit elsewhere: the list is still about this
    // word, and none opens. Without its snippet a list of options is about nothing.
    final untouched =
        !identical(_editing.codeLines, _lines) &&
        _editing.surroundings == _around &&
        !(_choosing && _snippet == null);
    _remember();
    if (typed) {
      _onTyped();
    } else if (!untouched) {
      // Nothing asked for a list here, and no answer still on the way.
      dismiss();
    }
  }

  void _remember() {
    _lines = _editing.codeLines;
    _around = _editing.surroundings;
  }

  /// Whether the text is still [text], with the caret in [around], or only the word at the caret
  /// grew since.
  bool _isSameOrGrown(String text, CaretSurroundings around) {
    final now = _editing.surroundings;
    final current = _editing.codeLines.asString(TextLineBreak.lf);
    if (now == around) return current == text;
    if (now.selected || around.selected || now.caretLine != around.caretLine) return false;
    if (now.after != around.after || !now.before.startsWith(around.before)) return false;
    final added = now.before.substring(around.before.length);
    if (identifierBefore(added) != added) return false;
    final lines = text.split('\n')..[around.caretLine] = now.line;
    return lines.join('\n') == current;
  }

  /// The user typed: offers what fits the word before the caret.
  void _onTyped() {
    if (_offerOptions(_optionsLikeText())) return;
    if (_pubspec case final pubspec?) {
      if (!pubspec.onTyped()) _answer = const <DartCompletion>[];
      _refresh();
      return;
    }
    final before = _editing.beforeCaret;
    if (before.isEmpty) {
      dismiss();
    } else if (_isForServer(before)) {
      // The entries would replace what the caret left behind.
      if (_answerPlace != _placeOfWord()) _answer = const <DartCompletion>[];
      if (open) _refresh();
      _requests.askSoon();
    } else {
      // Nothing to wait for.
      _requests.drop();
      _answer = const <DartCompletion>[];
      _refresh();
    }
  }

  /// Whether the server is asked after [before]: at a word or a `.`. Elsewhere it would list
  /// everything there is.
  static bool _isForServer(String before) {
    final last = before[before.length - 1];
    return last == '.' || isIdentifierCharacter(last);
  }

  /// Where the word before the caret is: its document line and what is before it there.
  ({int line, String before}) _placeOfWord() {
    final before = _editing.beforeCaret;
    final word = identifierBefore(before);
    return (line: _editing.caretLine, before: before.substring(0, before.length - word.length));
  }

  /// The word before the caret of a `pubspec.yaml`.
  PubspecWord _wordOfPubspec() {
    final lines = _editing.codeLines;
    final index = _editing.selection.extentIndex;
    return PubspecWord(
      line: _editing.caretLine,
      before: _editing.beforeCaret,
      above: Iterable<String>.generate(index, (i) => lines[index - 1 - i].text),
    );
  }

  /// Opens the list for the caret now (⌃Space), whatever is before it.
  void trigger() {
    if (_offerOptions(_optionsOfStop()) || _offerOptions(_optionsLikeText())) return;
    if (_pubspec case final pubspec?) {
      pubspec.askNow();
    } else {
      _requests.askNow();
    }
  }

  Future<DartCompletionAnswer> _ask() {
    _pubspec?.onAsked();
    return _completeAt(
      LspPosition(line: _editing.caretLine, character: _editing.selection.extentOffset),
    );
  }

  Future<DartCompletionAnswer> _completeAt(LspPosition position) {
    final text = _editing.text;
    final colon = _pubspec == null
        ? null
        : _wordOfPubspec().missingColon(after: _editing.surroundings.after);
    if (colon == null) return _analysis.complete(_document.path, text, position);
    final offset = TextLines(text).offsetOf(colon);
    final answer = _analysis.complete(
      _document.path,
      text.replaceRange(offset, offset, ':'),
      position,
    );
    // The colon was for this request only.
    _analysis.change(_document.path, text);
    return answer;
  }

  void _onAnswer(DartCompletionAnswer answer) {
    if (_pubspec case final pubspec?) {
      // In the server's order, the most popular package first: its `sortText` is the negative
      // popularity ("-9995", "-713"), which means nothing when compared as text.
      _answer = answer.items;
      _refresh(keepRow: _moved);
      pubspec.onAnswer(answer);
      return;
    }
    _answerPlace = _placeOfWord();
    _answer = List<DartCompletion>.of(answer.items)
      ..sort((a, b) => (a.sortText ?? a.label).compareTo(b.sortText ?? b.label));
    _refresh(keepRow: _moved);
    // There is no list a server that wakes up could fill.
    if (!open) _requests.drop();
  }

  /// The answer takes long: the snippets are shown without it.
  void _onLate() {
    if (!open) _refresh();
  }

  /// Shows [_answer] and the snippets for the word before the caret. The first row is highlighted,
  /// or with [keepRow] the one that is now, wherever it goes.
  void _refresh({bool keepRow = false}) {
    final items = _pubspec != null
        ? _wordOfPubspec().narrow(_answer, after: _editing.surroundings.after)
        : mergeCompletions(
            before: _editing.beforeCaret,
            line: _editing.caretLine,
            server: _answer,
            snippets: _index,
          );
    final row = keepRow && open ? _items[_highlighted] : null;
    final index = row == null ? -1 : items.indexWhere((item) => _isSameRow(item, row));
    _show(items, highlighted: index < 0 ? 0 : index, moved: index >= 0);
  }

  static bool _isSameRow(DartCompletion a, DartCompletion b) =>
      a.label == b.label &&
      a.kind == b.kind &&
      a.detail == b.detail &&
      a.insertText == b.insertText;

  void _show(
    List<DartCompletion> items, {
    int highlighted = 0,
    bool moved = false,
    bool choosing = false,
  }) {
    final wasOpen = open;
    _items = items;
    _highlighted = highlighted;
    _moved = moved;
    _choosing = choosing;
    // Without a list the answer has served: the next word gets its own. That of a pubspec counts as
    // long as its word is typed.
    if (!open && _pubspec == null) _answer = const <DartCompletion>[];
    if (open || wasOpen) notifyListeners();
  }

  /// All options of the active stop when its text is one of them: one the user typed instead is not
  /// to be replaced by the next Tab.
  List<String> _optionsOfStop() {
    final snippet = _snippet;
    if (snippet == null || !snippet.caretInStop) return const <String>[];
    return snippet.choices.contains(snippet.activeText) ? snippet.choices : const <String>[];
  }

  /// The options of the active stop that begin with its text.
  List<String> _optionsLikeText() {
    final snippet = _snippet;
    if (snippet == null || snippet.choices.isEmpty || !snippet.caretInStop) {
      return const <String>[];
    }
    final text = snippet.activeText.toLowerCase();
    return <String>[
      for (final option in snippet.choices)
        if (option.toLowerCase().startsWith(text)) option,
    ];
  }

  /// Shows the [options] of the active stop, the one it has highlighted; `false` without any.
  bool _offerOptions(List<String> options) {
    if (options.isEmpty) return false;
    _requests.drop();
    _answer = const <DartCompletion>[];
    final current = options.indexOf(_snippet!.activeText);
    _show(
      <DartCompletion>[
        for (final option in options)
          DartCompletion(label: option, kind: DartCompletionKind.other, insertText: option),
      ],
      highlighted: current < 0 ? 0 : current,
      choosing: true,
    );
    return true;
  }

  /// Moves the highlight by [step] rows, round the ends.
  void move(int step) {
    if (!open) return;
    _highlighted = (_highlighted + step) % _items.length;
    _moved = true;
    notifyListeners();
  }

  /// Closes the list; an answer still on the way does not open it again.
  void dismiss() {
    _requests.drop();
    _pubspec?.forget();
    _answer = const <DartCompletion>[];
    _show(const <DartCompletion>[]);
  }

  /// Inserts the highlighted row; `false` when nothing was inserted.
  Future<bool> accept() => open ? select(_items[_highlighted]) : Future<bool>.value(false);

  /// Inserts [item] at the caret: its edit (stretched to the caret if typing went on since the
  /// answer), its snippet, and the imports the analysis adds when resolving it; nothing when
  /// meanwhile more changes than that the word grows (`false`). An option goes into its stop.
  Future<bool> select(DartCompletion item) async {
    final choosing = _choosing;
    final fromServer = _answer.any((entry) => identical(entry, item));
    dismiss();
    if (choosing) {
      _applying.run(() => _snippet?.choose(item.insertText));
      _remember();
      return true;
    }
    var resolved = item;
    // An entry of a pubspec has all it inserts; resolving it would wait for pub.dev.
    if (item.data != null && _pubspec == null) {
      final text = _editing.codeLines.asString(TextLineBreak.lf);
      final around = _editing.surroundings;
      resolved = await _analysis.resolve(item);
      if (_disposed || !_isSameOrGrown(text, around)) return false;
      // Typing or ⌃Space can have asked again.
      dismiss();
    }
    _applying.run(_document.unfoldAll);
    final caret = LspPosition(
      line: _editing.selection.extentIndex,
      character: _editing.selection.extentOffset,
    );
    final completion = _pubspec != null
        ? _wordOfPubspec().completed(resolved, after: _editing.surroundings.after)
        : _stretched(resolved, caret);
    final outer = _snippet;
    _snippet = _applying.run(
      () => applyCompletion(
        _editing,
        completion,
        caret: caret,
        variables: snippetVariables(_document.path, DateTime.now()),
        within: outer,
        fromServer: fromServer,
      ),
    );
    _remember();
    if (!identical(_snippet, outer)) _offerOptions(_optionsOfStop());
    _pubspec?.onInserted();
    notifyListeners();
    return true;
  }

  /// [completion] with its edit up to the [caret].
  static DartCompletion _stretched(DartCompletion completion, LspPosition caret) {
    final edit = completion.edit;
    if (edit == null ||
        edit.range.end.line != caret.line ||
        edit.range.start.line != caret.line ||
        edit.range.start.character > caret.character) {
      return completion;
    }
    return DartCompletion(
      label: completion.label,
      kind: completion.kind,
      insertText: completion.insertText,
      isSnippet: completion.isSnippet,
      edit: LspTextEdit(
        range: LspRange(start: edit.range.start, end: caret),
        newText: edit.newText,
      ),
      additionalEdits: completion.additionalEdits,
    );
  }

  /// Applies the [edits] of an action, made for the text as it is now, as one undo step: the list
  /// closes, the snippet being filled in ends, and Tab goes through the places of the new one.
  void applyEdits(List<DartActionEdit> edits) {
    if (edits.isEmpty) return;
    endSnippet();
    _document.changeAsApp(
      writtenOut(edits),
      () => _snippet = _applying.run(() => applyActionEdits(_editing, edits)),
    );
    _remember();
    _offerOptions(_optionsOfStop());
    notifyListeners();
  }

  /// Tab in a snippet: the next stop; `false` when there is no snippet.
  bool nextStop() => _moveInSnippet((snippet) => snippet.next());

  /// ⇧Tab in a snippet: the previous stop; `false` when there is no snippet.
  bool previousStop() => _moveInSnippet((snippet) => snippet.previous());

  bool _moveInSnippet(bool Function(SnippetSession snippet) move) {
    final snippet = _snippet;
    if (snippet == null) return false;
    if (_applying.run(() => move(snippet))) {
      _remember();
      if (!snippet.active) _snippet = null;
      dismiss();
      _offerOptions(_optionsOfStop());
    }
    return true;
  }

  /// Esc in a snippet ends it.
  void endSnippet() {
    _snippet?.end();
    _snippet = null;
    dismiss();
  }

  @override
  void dispose() {
    _disposed = true;
    _requests.dispose();
    _pubspec?.forget();
    _editing.removeListener(_onEditing);
    super.dispose();
  }
}
