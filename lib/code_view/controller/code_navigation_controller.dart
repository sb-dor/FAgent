import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/caret_surroundings.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/completion_merge.dart';
import 'package:flutter_code_agent/code_view/controller/dart_names.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_hover_info}
/// What the hover card shows: the analysis's docs of the name, the errors and warnings under the
/// pointer, and where the pointer was (global).
/// {@endtemplate}
@immutable
final class CodeHoverInfo {
  /// {@macro code_hover_info}
  const CodeHoverInfo({required this.doc, required this.diagnostics, required this.anchor});

  /// The declaration and dartdoc; `null` when the analysis has none.
  final DartHover? doc;

  /// The errors and warnings whose range holds the position.
  final List<DartDiagnostic> diagnostics;

  /// The pointer when the card was asked for, global.
  final Offset anchor;
}

/// What the places of a [CodeJump] are.
enum CodeJumpKind {
  /// Where the name is declared.
  definitions,

  /// The classes of the name's type.
  typeDefinitions,

  /// Where the name is used.
  references,
}

/// What a click, F12 or ⇧F12 on [name] found: the [locations] of one [kind]; [failed] when the
/// search did not finish, so that nothing is known. A single one opens directly unless
/// [alwaysList]. For the uses of a class, [constructors] holds the names of its named constructors
/// after the dot; for everything else it is `null`. [isCurrent] turns `false` once the text or the
/// caret changed, something newer was asked for or the jump was dropped (the file is not shown any
/// more, the focus went elsewhere): what is still being prepared for the jump is then dropped.
typedef CodeJump = ({
  CodeJumpKind kind,
  String name,
  List<LspLocation> locations,
  bool failed,
  Set<String>? constructors,
  bool alwaysList,
  bool Function() isCurrent,
});

/// One use (or declaration) of a name: the file, its short [label], the 0-based [line], the name's
/// column in the file ([column]), and the trimmed code [text] of that line with the name at
/// [start]–[end] in it. [created]: the name is a class and the use creates an object of it.
typedef CodeReference = ({
  String path,
  String label,
  int line,
  int column,
  int start,
  int end,
  String text,
  bool created,
});

/// The first of the [rows] of each file, in their order.
List<CodeReference> firstOfEachFile(List<CodeReference> rows) {
  final paths = <String>{};
  return <CodeReference>[
    for (final row in rows)
      if (paths.add(row.path)) row,
  ];
}

int _compare(LspPosition a, LspPosition b) =>
    a.line != b.line ? a.line.compareTo(b.line) : a.character.compareTo(b.character);

/// Whether [position] is within [range] (an empty range holds its own start).
bool lspRangeContains(LspRange range, LspPosition position) {
  if (_compare(position, range.start) < 0) return false;
  final end = _compare(position, range.end);
  return end < 0 || (end == 0 && range.start == range.end);
}

/// {@template code_navigation_controller}
/// Hover, and what a click, F12 and ⇧F12 on a name open, of one tab, Dart or `pubspec.yaml`. The
/// pointer resting [hoverDelay] on a position asks the analysis for its docs; the card closes when
/// the pointer has left the name and the card for [hoverGrace], on any edit or caret move, and on
/// Esc. An answer that arrives after the text, the caret or the pointer moved is dropped.
/// A jump whose answer takes longer than [searchDelay] is a search in progress ([searching]).
/// In a Dart file [link] is the name that looks like a link, found without the analysis.
/// {@endtemplate}
final class CodeNavigationController extends ChangeNotifier {
  /// {@macro code_navigation_controller}
  CodeNavigationController({required this._document, required this._analysis}) {
    _document.editing.addListener(_onEditing);
  }

  final CodeDocument _document;
  final IDartAnalysisRepository _analysis;

  /// How long the pointer rests before the card is asked for.
  static const Duration hoverDelay = Duration(milliseconds: 500);

  /// How long the card stays after the pointer left, so it can move into the card.
  static const Duration hoverGrace = Duration(milliseconds: 150);

  /// How long a jump goes without an answer before it is [searching].
  static const Duration searchDelay = Duration(milliseconds: 300);

  CodeLineEditingController get _editing => _document.editing;

  /// The card's content; `null` while no card shows.
  CodeHoverInfo? get hover => _hover;
  CodeHoverInfo? _hover;

  /// The range of the name the card is about (or of its first diagnostic).
  LspRange? _hoverRange;

  /// Grows with every pointer move, edit and dismissal; an older answer is dropped.
  int _asks = 0;

  /// Grows with every jump asked for or dropped; the answer of an older one is dropped.
  int _jumps = 0;

  /// Whether the newest jump is still wanted; `null` when none is or it was dropped.
  bool Function()? _isCurrent;

  /// Whether the newest jump has waited for its answer longer than [searchDelay].
  ValueListenable<bool> get searching => _searching;
  final ValueNotifier<bool> _searching = ValueNotifier<bool>(false);
  Timer? _slow;
  Timer? _delay;
  Timer? _grace;
  bool _disposed = false;

  /// The name that looks like a link; `null` when none does. An edit clears it.
  ValueListenable<LspRange?> get link => _link;
  final ValueNotifier<LspRange?> _link = ValueNotifier<LspRange?>(null);

  /// The names of the text [_namesOf].
  DartNames? _names;
  CodeLines? _namesOf;

  /// Makes the name at [position] the [link]; `null`, or a place without a name: there is none.
  void linkAt(LspPosition? position) {
    if (_disposed) return;
    _link.value = position == null || !isDartFile(_document.path) ? null : _dartNames.at(position);
  }

  DartNames get _dartNames {
    final lines = _editing.codeLines;
    final names = _names;
    if (names != null && identical(lines, _namesOf)) return names;
    _namesOf = lines;
    return _names = DartNames(lines.asString(TextLineBreak.lf));
  }

  /// The pointer is over [position] of the text (`null`: over no text), at [global]. Without
  /// [opens] no card is asked for; the open one stays while the pointer is on its name.
  void pointerAt(LspPosition? position, Offset global, {bool opens = true}) {
    if (_disposed) return;
    if (position == null) {
      pointerLeft();
      return;
    }
    final range = _hoverRange;
    if (_hover != null && range != null && lspRangeContains(range, position)) {
      _grace?.cancel();
      return;
    }
    if (!opens) {
      pointerLeft();
      return;
    }
    _delay?.cancel();
    final ask = ++_asks;
    _delay = Timer(hoverDelay, () => _ask(ask, position, global).ignore());
    if (_hover != null) _startGrace();
  }

  /// The pointer left the text: the card closes unless it moves into it.
  void pointerLeft() {
    if (_disposed) return;
    _delay?.cancel();
    _asks++;
    if (_hover != null) _startGrace();
  }

  /// Forgets the card that is on its way; an open one stays.
  void cancelHover() {
    _delay?.cancel();
    _asks++;
  }

  /// The pointer is in the card: it stays.
  void keepHover() => _grace?.cancel();

  /// Closes the card and forgets any answer on the way.
  void dismissHover() {
    _delay?.cancel();
    _grace?.cancel();
    _asks++;
    if (_hover == null) return;
    _hover = null;
    _hoverRange = null;
    if (!_disposed) notifyListeners();
  }

  void _startGrace() {
    _grace?.cancel();
    _grace = Timer(hoverGrace, dismissHover);
  }

  Future<void> _ask(int ask, LspPosition position, Offset global) async {
    final lines = _editing.codeLines;
    final selection = _editing.selection;
    final doc = await _analysis.hover(_document.path, _editing.text, position);
    if (_disposed ||
        ask != _asks ||
        !identical(lines, _editing.codeLines) ||
        selection != _editing.selection) {
      return;
    }
    final diagnostics = <DartDiagnostic>[
      for (final diagnostic in _document.diagnostics.value)
        if (lspRangeContains(diagnostic.range, position)) diagnostic,
    ];
    if (doc == null && diagnostics.isEmpty) return;
    _grace?.cancel();
    _hover = CodeHoverInfo(doc: doc, diagnostics: diagnostics, anchor: global);
    _hoverRange =
        doc?.range ??
        (diagnostics.isEmpty ? null : diagnostics.first.range) ??
        LspRange(start: position, end: position);
    notifyListeners();
  }

  /// What a click on the name at [position] opens: its declaration, or its uses when it is the
  /// declaration itself; with [toType], the class of its type. In `pubspec.yaml` always the
  /// definition. `null` when the text or the caret changed, something newer was asked for or the
  /// jump was dropped before the answers came.
  Future<CodeJump?> jumpFrom(LspPosition position, {bool toType = false}) async {
    final name = _nameAt(position);
    if (name == null) return null;
    return _search((current) async {
      if (toType && isDartFile(_document.path)) {
        final types = await _analysis.typeDefinition(_document.path, _editing.text, position);
        return _jump(CodeJumpKind.typeDefinitions, name.text, types, current);
      }
      return _definitionOrUses(position, name, current);
    });
  }

  /// [jumpFrom] the caret; right after a name is on the name.
  Future<CodeJump?> jumpFromCaret() => jumpFrom(_caret);

  /// Every use of the name at the caret, its declaration included; `null` as [jumpFrom] is.
  Future<CodeJump?> referencesAtCaret() async {
    final position = _caret;
    final name = _nameAt(position);
    if (name == null) return null;
    return _search((current) async {
      final references = await _analysis.references(_document.path, _editing.text, position);
      return _jump(CodeJumpKind.references, name.text, references, current, alwaysList: true);
    });
  }

  Future<CodeJump?> _definitionOrUses(
    LspPosition position,
    ({String text, LspPosition start}) name,
    bool Function() current,
  ) async {
    final path = _document.path;
    final text = _editing.text;
    final definitions = await _analysis.definition(path, text, position);
    if (!current()) return null;
    CodeJump definition() => _jump(CodeJumpKind.definitions, name.text, definitions, current);
    if (definitions == null || !isDartFile(path)) return definition();

    List<LspLocation>? references;
    List<DartSymbol>? symbols;
    var declaration = definitions
        .where((location) => location.path == path && lspRangeContains(location.range, name.start))
        .firstOrNull
        ?.range;
    if (declaration == null && definitions.isEmpty) {
      // The server knows no definition of the variable in `for (final item in items)`. A keyword
      // is not asked about: the server would search for the uses of what it declares.
      if (_dartNames.at(name.start) == null) return definition();
      references = await _analysis.references(path, text, position);
      if (!current()) return null;
      if (references == null) return _jump(CodeJumpKind.references, name.text, null, current);
      declaration = references
          .where((location) => location.path == path && location.range.start == name.start)
          .firstOrNull
          ?.range;
    } else if (declaration == null && definitions.any((location) => location.path == path)) {
      // The definition of an enum's value is the enum, or the constructor it calls.
      symbols = await _analysis.documentSymbols(path, text);
      if (!current()) return null;
      declaration = _declarationIn(symbols, name.text, name.start);
    }
    if (declaration == null) return definition();

    final (uses, outline) = await (
      references == null
          ? _analysis.references(path, text, position)
          : Future<List<LspLocation>?>.value(references),
      symbols == null
          ? _analysis.documentSymbols(path, text)
          : Future<List<DartSymbol>>.value(symbols),
    ).wait;
    if (!current()) return null;
    if (uses == null) return _jump(CodeJumpKind.references, name.text, null, current);
    final constructors = _constructorsOf(declaration, outline);
    return _jump(
      CodeJumpKind.references,
      name.text,
      <LspLocation>[
        for (final use in uses)
          if (use.path != path ||
              (use.range.start != declaration.start &&
                  !(constructors ?? const <DartSymbol>[]).any(
                    (constructor) => _isNameOf(constructor, use.range.start),
                  )))
            use,
      ],
      current,
      constructors: constructors == null
          ? null
          : <String>{
              for (final constructor in constructors)
                if (constructor.name.indexOf('.') case final dot when dot >= 0)
                  constructor.name.substring(dot + 1),
            },
    );
  }

  /// A jump with the places [locations]; `null`: the search did not finish.
  static CodeJump _jump(
    CodeJumpKind kind,
    String name,
    List<LspLocation>? locations,
    bool Function() isCurrent, {
    Set<String>? constructors,
    bool alwaysList = false,
  }) => (
    kind: kind,
    name: name,
    locations: locations ?? const <LspLocation>[],
    failed: locations == null,
    constructors: constructors,
    alwaysList: alwaysList,
    isCurrent: isCurrent,
  );

  /// Runs [ask] as the newest jump, with the text and the caret as they are now, and closes the
  /// card. `null` once the jump is not wanted any more, which the function given to [ask] tells.
  Future<CodeJump?> _search(Future<CodeJump?> Function(bool Function() current) ask) async {
    dismissHover();
    dropJump();
    final jump = _jumps;
    final lines = _editing.codeLines;
    final selection = _editing.selection;
    bool current() =>
        !_disposed &&
        jump == _jumps &&
        identical(lines, _editing.codeLines) &&
        selection == _editing.selection;
    _isCurrent = current;
    _slow = Timer(searchDelay, () => _searching.value = true);
    final found = await ask(current).whenComplete(() {
      // A newer jump has a search of its own.
      if (jump == _jumps) _endSearch();
    });
    return current() ? found : null;
  }

  /// Forgets the jump that is on its way, or whose places are being prepared: the user went on to
  /// something else.
  void dropJump() {
    _jumps++;
    _isCurrent = null;
    _endSearch();
  }

  void _endSearch() {
    _slow?.cancel();
    if (!_disposed) _searching.value = false;
  }

  LspPosition get _caret =>
      LspPosition(line: _editing.caretLine, character: _editing.selection.extentOffset);

  /// The identifier around [position] (empty when there is none) and where it starts; `null` when
  /// the text has no such line, or hides it in a folded block.
  ({String text, LspPosition start})? _nameAt(LspPosition position) {
    final index = _editing.codeLines.lineIndex2Index(position.line);
    if (index.index < 0 || index.chunkIndex >= 0) return null;
    final line = _editing.codeLines[index.index].text;
    var end = position.character.clamp(0, line.length);
    final start = end - identifierBefore(line.substring(0, end)).length;
    while (end < line.length && isIdentifierCharacter(line[end])) {
      end++;
    }
    return (
      text: line.substring(start, end),
      start: LspPosition(line: position.line, character: start),
    );
  }

  /// Where the declaration of [name] that starts at [start] is named, among [symbols] and those in
  /// them; `null` when there is none. A constructor is none: its name goes to the class. Nor is an
  /// extension without a name, whose range is that of the class it is on.
  static LspRange? _declarationIn(List<DartSymbol> symbols, String name, LspPosition start) {
    for (final symbol in symbols) {
      if (symbol.kind != DartSymbolKind.constructor &&
          symbol.name == name &&
          lspRangeContains(symbol.selectionRange, start)) {
        return symbol.selectionRange;
      }
      if (_declarationIn(symbol.children, name, start) case final range?) return range;
    }
    return null;
  }

  /// The constructors of the class whose name is at [declaration]; `null` when no class is declared
  /// there. Only the top level has classes: the values of an enum have the kind of the enum.
  static List<DartSymbol>? _constructorsOf(LspRange declaration, List<DartSymbol> symbols) {
    for (final symbol in symbols) {
      if (symbol.kind != DartSymbolKind.classLike || symbol.selectionRange != declaration) continue;
      return <DartSymbol>[
        for (final child in symbol.children)
          if (child.kind == DartSymbolKind.constructor) child,
      ];
    }
    return null;
  }

  /// Whether a reference to the class at [start] is its name in the declaration of [constructor].
  static bool _isNameOf(DartSymbol constructor, LspPosition start) =>
      _compare(start, constructor.range.start) >= 0 &&
      _compare(start, constructor.selectionRange.end) < 0;

  void _onEditing() {
    // Typing, a click or a caret move: the card and any answer on the way are stale.
    if (_hover != null || _delay?.isActive == true) dismissHover();
    if (_isCurrent case final current? when !current()) dropJump();
    if (!identical(_editing.codeLines, _namesOf)) _link.value = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _delay?.cancel();
    _grace?.cancel();
    _slow?.cancel();
    _editing.removeListener(_onEditing);
    _link.dispose();
    _searching.dispose();
    super.dispose();
  }
}
