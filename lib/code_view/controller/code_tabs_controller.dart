import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_history.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/code_view_state_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// {@template code_tabs_controller}
/// The Code view of one project: Chat, Both or Code, the open files in tab order and the active
/// one, and the explorer's width, remembered between launches. Documents live while their tab is
/// open.
/// {@endtemplate}
final class CodeTabsController extends ChangeNotifier {
  /// {@macro code_tabs_controller}
  CodeTabsController({
    required this._projectId,
    required this._root,
    required this._files,
    required this._state,
    required Stream<FileChange> changes,
  }) {
    // A failed watch only stops updates; the open files stay as they are.
    _subscription = changes.listen(_onChange, onError: (Object _) {});
  }

  final int _projectId;
  final String _root;
  final ICodeFilesRepository _files;
  final ICodeViewStateRepository _state;
  late final StreamSubscription<FileChange> _subscription;

  /// The explorer's width bounds.
  static const double minExplorerWidth = 180;

  /// The explorer's width bounds.
  static const double maxExplorerWidth = 480;

  /// How long after the last change the state is saved.
  static const Duration saveDelay = Duration(milliseconds: 300);

  /// The open files in tab order.
  List<CodeDocument> get tabs => List<CodeDocument>.unmodifiable(_tabs);
  final List<CodeDocument> _tabs = <CodeDocument>[];

  /// The shown file; `null` without tabs.
  CodeDocument? get active => _active;
  CodeDocument? _active;

  /// What the chat column shows.
  CodeViewMode get mode => _mode;
  CodeViewMode _mode = CodeViewMode.chat;

  /// The explorer's width.
  double get explorerWidth => _explorerWidth;
  double _explorerWidth = kDefaultExplorerWidth;

  /// Unsaved open files.
  int get unsavedCount => _tabs.where((tab) => tab.dirty).length;

  /// [setMode] or [setExplorerWidth] were called: [restore] keeps those over the saved ones.
  bool _modeChosen = false;
  bool _widthChosen = false;

  Timer? _saveTimer;
  bool _disposed = false;

  /// Files being opened, so two quick opens of one file make one tab.
  final Map<String, Future<CodeDocument>> _opening = <String, Future<CodeDocument>>{};

  /// Brings back the remembered mode, tabs and width; files gone since are dropped.
  Future<void> restore() async {
    final saved = await _state.load(_projectId);
    if (_disposed) return;
    // A choice made while the saved state was loading is newer than it.
    if (!_modeChosen) _mode = saved.mode;
    if (!_widthChosen) {
      _explorerWidth = saved.explorerWidth.clamp(minExplorerWidth, maxExplorerWidth);
    }
    for (final relative in saved.tabs) {
      final path = p.join(_root, relative);
      if (_tabs.any((tab) => tab.path == path)) continue;
      try {
        _adopt(path, await _read(path));
      } on io.FileSystemException {
        // Gone since the last launch.
      }
      if (_disposed) return;
    }
    final active = saved.activeTab == null ? null : p.join(_root, saved.activeTab!);
    _active = _tabs.where((tab) => tab.path == active).firstOrNull ?? _tabs.lastOrNull ?? _active;
    notifyListeners();
  }

  /// Opens [path] in a tab (or the one it already has) and activates it; with [line] (1-based)
  /// the caret goes to that line at [column] (0-based, UTF-16), every fold opened. A file outside
  /// the project opens read-only.
  ///
  /// Throws [io.PathNotFoundException] when the file does not exist.
  Future<CodeDocument> open(String path, {int? line, int column = 0}) async {
    final found = _tabOf(path) ?? await _read(path);
    if (_disposed) return found;
    final document = _adopt(path, found);
    _active = document;
    if (line != null) _placeCaret(document, line - 1, column);
    _changed();
    return document;
  }

  /// Opens the files of [places] in tabs, in order and with one notification, each with the caret
  /// at its place, and activates the first; a file that does not exist is skipped. Returns the
  /// first one opened, `null` when there is none.
  Future<CodeDocument?> openAll(List<CodePlace> places) async {
    Future<CodeDocument?> find(String path) async {
      try {
        return _tabOf(path) ?? await _read(path);
      } on io.PathNotFoundException {
        return null;
      }
    }

    final documents = await Future.wait(<Future<CodeDocument?>>[
      for (final place in places) find(place.path),
    ]);
    if (_disposed) return null;
    CodeDocument? first;
    for (final (index, found) in documents.indexed) {
      final (:path, :position) = places[index];
      // While the other files were read, the user can have closed the tab found then, or opened
      // the file in another one.
      final document = found == null || found.disposed ? _tabOf(path) : _adopt(path, found);
      if (document == null) continue;
      _placeCaret(document, position.line, position.character);
      first ??= document;
    }
    if (first == null) return null;
    _active = first;
    _changed();
    return first;
  }

  /// The tab of [path]: [found], added when it is not a tab yet, or the one the file got while
  /// [found] waited to be added; [found] is then not needed. Whoever shares the read of [found]
  /// comes here too, and gets the same tab.
  CodeDocument _adopt(String path, CodeDocument found) {
    final tab = _tabOf(path);
    if (tab == null) {
      _add(found);
      return found;
    }
    if (!identical(tab, found) && !found.disposed) found.dispose();
    return tab;
  }

  CodeDocument? _tabOf(String path) => _tabs.where((tab) => tab.path == path).firstOrNull;

  /// Reads the file [path], which has no tab yet; one that is being read already is not read twice.
  Future<CodeDocument> _read(String path) => _opening[path] ??=
      CodeDocument.open(path, files: _files, readOnly: !p.isWithin(_root, path)).whenComplete(() {
        // A block, not an arrow: `remove` returns this very future, and whenComplete would wait
        // for it.
        _opening.remove(path);
      });

  /// Puts the caret of a text [document] at [line] and [column] (both 0-based), every fold opened.
  void _placeCaret(CodeDocument document, int line, int column) {
    if (document.kind != CodeDocumentKind.text) return;
    document.unfoldAll();
    final editing = document.editing;
    final index = line.clamp(0, editing.lineCount - 1);
    editing
      ..selection = CodeLineSelection.collapsed(
        index: index,
        offset: column.clamp(0, editing.codeLines[index].text.length),
      )
      ..makeCursorCenterIfInvisible();
  }

  void _add(CodeDocument document) {
    _tabs.add(document);
    document.addListener(notifyListeners);
  }

  /// Shows the open file [path].
  void activate(String path) {
    final document = _tabs.where((tab) => tab.path == path).firstOrNull;
    if (document == null || identical(document, _active)) return;
    _active = document;
    _changed();
  }

  /// Told by [replaceFile] and [_openAgain] about the document that takes the place of `old`, which
  /// is disposed right after.
  void Function(CodeDocument old, CodeDocument replacement)? onReplaced;

  /// The tab of [from] shows [to] now, at the same place among the tabs, active if it was, with the
  /// caret where it was. The file [from] is gone; nothing happens without a tab of it, or when that
  /// has unsaved edits: they stay in it.
  ///
  /// With the [content] of [to] given, the tab changes before this returns; else [to] is read
  /// first. Throws [io.PathNotFoundException] when it does not exist.
  Future<void> replaceFile(String from, String to, {FileContent? content}) async {
    if (_tabOf(from) == null) return;
    final read = content == null
        ? await CodeDocument.open(to, files: _files)
        : CodeDocument.read(to, content, files: _files);
    final old = _tabOf(from);
    if (old == null || old.unsaved) return read.dispose();
    // It can have been opened under its new name already.
    final other = _tabOf(to);
    final replacement = other ?? read;
    if (other == null) {
      read.addListener(notifyListeners);
      _copyCaret(old, read);
    } else {
      read.dispose();
      _tabs.remove(other);
    }
    _replace(old, replacement);
  }

  /// Puts [replacement], which is listened to already, in the place of [old] and disposes that.
  void _replace(CodeDocument old, CodeDocument replacement) {
    _tabs[_tabs.indexOf(old)] = replacement;
    if (identical(old, _active)) _active = replacement;
    onReplaced?.call(old, replacement);
    old
      ..removeListener(notifyListeners)
      ..dispose();
    _changed();
  }

  /// The file of [old], which could not be shown as text, changed: its tab shows the text if there
  /// is one now. An agent can have been halfway through writing it when it was opened.
  Future<void> _openAgain(CodeDocument old) async {
    final CodeDocument read;
    try {
      read = await CodeDocument.open(old.path, files: _files);
    } on io.PathNotFoundException {
      return;
    }
    if (read.kind != CodeDocumentKind.text || !_tabs.contains(old)) return read.dispose();
    read.addListener(notifyListeners);
    _replace(old, read);
    // A change during the read was told to [old].
    await read.onDiskChange(FileChangeKind.modified);
  }

  /// Puts the caret of [to] where that of [from] is, as far as the text goes.
  void _copyCaret(CodeDocument from, CodeDocument to) {
    final editing = to.editing;
    int line(int index) => index.clamp(0, editing.codeLines.length - 1);
    int column(int index, int offset) =>
        offset.clamp(0, editing.codeLines[line(index)].text.length);
    // In lines of the document: [from] can have folded blocks.
    final selection = from.editing.unfoldLineSelection;
    editing.selection = selection.copyWith(
      baseIndex: line(selection.baseIndex),
      baseOffset: column(selection.baseIndex, selection.baseOffset),
      extentIndex: line(selection.extentIndex),
      extentOffset: column(selection.extentIndex, selection.extentOffset),
    );
  }

  /// Closes the tab of [path]; a tab with unsaved edits stays (and `false` is returned) unless
  /// [discard].
  bool close(String path, {bool discard = false}) {
    final index = _tabs.indexWhere((tab) => tab.path == path);
    if (index < 0) return true;
    final document = _tabs[index];
    if (document.dirty && !discard) return false;
    _tabs.removeAt(index);
    if (identical(document, _active)) {
      _active = _tabs.isEmpty ? null : _tabs[index.clamp(0, _tabs.length - 1)];
    }
    document
      ..removeListener(notifyListeners)
      ..dispose();
    _changed();
    return true;
  }

  /// Shows the chat, the code or both.
  void setMode(CodeViewMode mode) {
    _modeChosen = true;
    if (mode == _mode) return;
    _mode = mode;
    _changed();
  }

  /// Sets the explorer's width within [minExplorerWidth] and [maxExplorerWidth].
  void setExplorerWidth(double width) {
    _widthChosen = true;
    final clamped = width.clamp(minExplorerWidth, maxExplorerWidth);
    if (clamped == _explorerWidth) return;
    _explorerWidth = clamped;
    _changed();
  }

  /// Runs before every [save] (formatting); it must not throw (the workspace's one reports a failed
  /// format and lets the file be saved as it is).
  Future<void> Function(CodeDocument document)? beforeSave;

  /// Saves [document] after [beforeSave].
  ///
  /// Throws [FileChangedOnDiskException] as [CodeDocument.save] does.
  Future<void> save(CodeDocument document, {bool overwrite = false}) async {
    if (document.kind != CodeDocumentKind.text || document.readOnly) return;
    await beforeSave?.call(document);
    await document.save(overwrite: overwrite);
  }

  /// Saves every unsaved tab; `false` when one stays unsaved (changed on disk or a failed write).
  Future<bool> saveAll() async {
    var all = true;
    for (final document in List<CodeDocument>.of(_tabs)) {
      if (!document.dirty) continue;
      try {
        await save(document);
      } on FileChangedOnDiskException {
        all = false;
        continue;
      }
      if (document.dirty) all = false;
    }
    return all;
  }

  void _onChange(FileChange change) {
    for (final document in List<CodeDocument>.of(_tabs)) {
      if (document.path == change.path ||
          (change.kind == FileChangeKind.deleted && p.isWithin(change.path, document.path))) {
        switch (document.kind) {
          case CodeDocumentKind.text || CodeDocumentKind.image:
            document.onDiskChange(change.kind).ignore();
          case CodeDocumentKind.notText || CodeDocumentKind.tooLarge || CodeDocumentKind.unreadable:
            _openAgain(document).ignore();
        }
      }
    }
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, _saveState);
  }

  void _saveState() {
    _saveTimer = null;
    _state
        .save(
          _projectId,
          CodeViewState(
            mode: _mode,
            tabs: <String>[
              for (final tab in _tabs)
                if (!tab.readOnly) p.relative(tab.path, from: _root),
            ],
            activeTab: _active == null || _active!.readOnly
                ? null
                : p.relative(_active!.path, from: _root),
            explorerWidth: _explorerWidth,
          ),
        )
        .ignore();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_saveTimer != null) {
      _saveTimer!.cancel();
      _saveState();
    }
    _subscription.cancel().ignore();
    for (final document in _tabs) {
      document
        ..removeListener(notifyListeners)
        ..dispose();
    }
    _tabs.clear();
    super.dispose();
  }
}
