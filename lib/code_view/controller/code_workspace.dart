import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show FocusManager, FocusNode, ScrollController;
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/code_view/controller/caret_surroundings.dart';
import 'package:flutter_code_agent/code_view/controller/code_creation.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_history.dart';
import 'package:flutter_code_agent/code_view/controller/code_tabs_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_analysis_controller.dart';
import 'package:flutter_code_agent/code_view/controller/file_tree_controller.dart';
import 'package:flutter_code_agent/code_view/controller/project_changes.dart';
import 'package:flutter_code_agent/code_view/controller/project_renames.dart';
import 'package:flutter_code_agent/code_view/controller/rename_planner.dart';
import 'package:flutter_code_agent/code_view/data/code_files_repository.dart';
import 'package:flutter_code_agent/code_view/data/code_package_labels.dart';
import 'package:flutter_code_agent/code_view/data/code_view_state_repository.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// {@template code_workspace}
/// The Code view of one project: its explorer and its tabs, both following one watch of the
/// project's folder, and the Dart [analysis] of its open files.
///
/// The analysis runs only for code that is shown (the project is [selected] and the mode is not
/// Chat); once the code was hidden for [sleepAfter], it sleeps.
/// {@endtemplate}
final class CodeWorkspace {
  /// {@macro code_workspace}
  CodeWorkspace({
    required this.projectId,
    required this.root,
    required ICodeFilesRepository files,
    required ICodeViewStateRepository state,
    IDartAnalysisRepository? analysis,
    ISnippetsRepository? snippets,
    bool Function()? formatOnSave,
    bool Function()? builtinSnippets,
    this._closingLabels,
  }) : _analysis = analysis,
       _formatOnSave = formatOnSave ?? _always {
    final noted = _files = DiskRestFiles(files, _disk);
    this.analysis = analysis == null
        ? null
        : DartAnalysisController(
            repository: analysis,
            root: root,
            disk: _disk,
            textOf: (path) => changes.textOrNull(path),
            snippets: snippets,
            builtinSnippets: builtinSnippets,
          );
    // One watch for both; it stops once both stopped listening.
    final onDisk = noted
        .watch(root)
        .asBroadcastStream(onCancel: (subscription) => subscription.cancel());
    tree = FileTreeController(files: noted, root: root, changes: onDisk)..load();
    tabs = CodeTabsController(
      projectId: projectId,
      root: root,
      files: noted,
      state: state,
      changes: onDisk,
    );
    changes = ProjectChanges(files: noted, tabs: tabs, root: root)..onRenamed = _onRenamed;
    renames = ProjectRenames(changes);
    _diagnostics = _analysis?.diagnostics.listen(_onDiagnostics);
    _firstAnalyses = _analysis?.analyzed.listen(_dropUnreported);
    _labelled = _analysis?.labels.listen(_onLabels);
    _closingLabels?.addListener(_showLabels);
    // Nothing is shown yet: the restored tabs start no server.
    _analysis?.sleep().ignore();
    tabs
      ..beforeSave = _formatBeforeSave
      ..onReplaced = _onReplaced
      ..addListener(_dropClosedViews)
      ..addListener(_syncAnalysis)
      ..addListener(_followShown)
      ..addListener(_revealActive)
      ..restore().ignore();
  }

  /// The Dart analysis of the project for the widgets; `null` without one (tests).
  late final DartAnalysisController? analysis;

  /// The repository behind [analysis]: the workspace tells it about open files and listens to its
  /// diagnostics.
  final IDartAnalysisRepository? _analysis;

  late final ICodeFilesRepository _files;

  /// Whether the Dart files rest, for the renames.
  final DiskRest _disk = DiskRest();

  /// Whether saving formats Dart files (the app setting).
  final bool Function() _formatOnSave;

  static bool _always() => true;

  /// Whether the closing labels are shown (the app setting); they are when `null`.
  final ValueListenable<bool>? _closingLabels;

  void _showLabels() {
    for (final document in tabs.tabs) {
      document.labelsShown = _closingLabels?.value ?? true;
    }
  }

  Future<void> _formatBeforeSave(CodeDocument document) async {
    final analysis = this.analysis;
    if (analysis == null || !_formatOnSave()) return;
    // An edit now would stop the rename whose files are written, and take it back.
    while (changes.busy) {
      await changes.idle;
    }
    // Its file has another name since, or the project was closed.
    if (document.disposed) return;
    try {
      await analysis.format(document);
    } on Object catch (error, stackTrace) {
      // The file is worth more than its formatting: it is saved as it is, and the failure (a bug
      // in the formatter or its edits) is reported.
      unawaited(ErrorUtil.logError(error, stackTrace, hint: 'format before save failed'));
    }
  }

  /// Short names of files outside the project, from its `.dart_tool/package_config.json`; read
  /// once, on first use.
  Future<CodePackageLabels> get labels => _labels ??= _loadLabels();
  Future<CodePackageLabels>? _labels;

  Future<CodePackageLabels> _loadLabels() async {
    final home = io.Platform.environment['HOME'] ?? '';
    final configDir = p.join(root, '.dart_tool');
    try {
      final content = await _files.read(p.join(configDir, 'package_config.json'));
      return CodePackageLabels.parse(content.text, configDir: configDir, home: home);
    } on Object {
      return CodePackageLabels.none(home: home);
    }
  }

  /// The last diagnostics the analysis published, by file (it analyzes the whole project).
  final Map<String, List<DartDiagnostic>> _published = <String, List<DartDiagnostic>>{};
  StreamSubscription<DartFileDiagnostics>? _diagnostics;
  StreamSubscription<Set<String>>? _firstAnalyses;
  StreamSubscription<DartFileLabels>? _labelled;

  /// The files the analysis reports errors in.
  ValueListenable<Set<String>> get filesWithErrors => _filesWithErrors;
  final ValueNotifier<Set<String>> _filesWithErrors = ValueNotifier<Set<String>>(const <String>{});

  void _onDiagnostics(DartFileDiagnostics published) {
    _published[published.path] = published.diagnostics;
    for (final document in tabs.tabs) {
      if (document.path == published.path) document.setDiagnostics(published.diagnostics);
    }
    _updateFilesWithErrors();
  }

  /// Nothing is kept for a file that is opened again: the server sends its labels anew.
  void _onLabels(DartFileLabels published) {
    if (!isDartFile(published.path)) return;
    for (final document in tabs.tabs) {
      if (document.path == published.path) document.setLabels(published.labels);
    }
  }

  /// The places left in the file [from] are in [to] now, and what the analysis said about [from] is
  /// outdated: it says it again about [to].
  void _onRenamed(String from, String to) {
    history.renameFile(from, to);
    _published.remove(from);
    _updateFilesWithErrors();
  }

  /// A new server may say nothing about a file that has no errors any more: once its first analysis
  /// ended, what the one before it said about files not in [reported] is outdated.
  void _dropUnreported(Set<String> reported) {
    _published.removeWhere((path, _) => !reported.contains(path));
    for (final document in tabs.tabs) {
      if (!reported.contains(document.path)) document.setDiagnostics(const <DartDiagnostic>[]);
    }
    _updateFilesWithErrors();
  }

  void _updateFilesWithErrors() {
    _filesWithErrors.value = <String>{
      for (final MapEntry(key: path, value: diagnostics) in _published.entries)
        if (diagnostics.any((d) => d.severity == DartSeverity.error)) path,
    };
  }

  /// The text each open text document had when the analysis last heard of it.
  final Map<CodeDocument, (CodeLines, VoidCallback)> _analyzed =
      <CodeDocument, (CodeLines, VoidCallback)>{};

  /// Tells the analysis about tabs that opened and closed since the last change of [tabs].
  void _syncAnalysis() {
    final analysis = _analysis;
    if (analysis == null) return;
    final open = tabs.tabs.where((tab) => tab.kind == CodeDocumentKind.text).toSet();
    for (final document in _analyzed.keys.where((document) => !open.contains(document)).toList()) {
      final (_, listener) = _analyzed.remove(document)!;
      document.editing.removeListener(listener);
      analysis.close(document.path);
    }
    for (final document in open.where((document) => !_analyzed.containsKey(document))) {
      void listener() {
        final codeLines = document.editing.codeLines;
        final (sent, _) = _analyzed[document]!;
        // The selection moves without an edit; only new text is sent.
        if (identical(codeLines, sent)) return;
        _analyzed[document] = (codeLines, listener);
        analysis.change(document.path, document.editing.text);
      }

      _analyzed[document] = (document.editing.codeLines, listener);
      document.editing.addListener(listener);
      document.labelsShown = _closingLabels?.value ?? true;
      analysis.open(document.path, document.editing.text);
      // A file opened again shows what the analysis reported about it before.
      if (_published[document.path] case final diagnostics?) document.setDiagnostics(diagnostics);
    }
  }

  /// How long the code must be hidden before the analysis sleeps.
  static const Duration sleepAfter = Duration(minutes: 5);

  /// Whether the window shows this project.
  bool get selected => _selected;
  bool _selected = false;
  set selected(bool value) {
    if (value == _selected) return;
    _selected = value;
    _followShown();
  }

  /// Whether the analysis was last told to wake.
  bool _awake = false;

  /// Runs from the moment the code was hidden; kept once it fired, until the analysis sleeps or
  /// the code is shown.
  Timer? _sleepTimer;
  bool _closed = false;

  /// Wakes the analysis when the code is shown, and puts it to sleep once the code was hidden for
  /// [sleepAfter]. An unsaved Dart file puts that off, because saving formats it through the
  /// server.
  void _followShown() {
    if (_closed) return;
    if (_selected && tabs.mode != CodeViewMode.chat) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      if (_awake) return;
      _awake = true;
      _analysis?.wake();
      return;
    }
    if (!_awake) return;
    final timer = _sleepTimer ??= Timer(sleepAfter, _followShown);
    if (timer.isActive || tabs.tabs.any((tab) => tab.dirty && isDartFile(tab.path))) return;
    _sleepTimer = null;
    _awake = false;
    _analysis?.sleep().ignore();
  }

  /// `projects.id`.
  final int projectId;

  /// The project's folder.
  final String root;

  /// The explorer.
  late final FileTreeController tree;

  /// The file the explorer was last brought to.
  String? _revealed;

  /// Brings the explorer to the file on screen, however the user got there. Only when it is another
  /// one: the tabs also tell about edits, and a folder the user closed stays closed.
  void _revealActive() {
    final path = tabs.active?.path;
    if (path == _revealed) return;
    _revealed = path;
    if (path != null) tree.reveal(path);
  }

  /// The open files.
  late final CodeTabsController tabs;

  /// Changes of several files at once, and their undo.
  late final ProjectChanges changes;

  /// Makes the renames, and what there is to say about them.
  late final ProjectRenames renames;

  /// What [found], asked for in the file [caretPath], changes in the project, for [changes] to
  /// apply; `null` when the code changed meanwhile (see [RenamePlanner.plan]) or without an analysis.
  Future<RenamePlan?> planRename(CodeRenameFound found, {required String caretPath}) async {
    final analysis = _analysis;
    if (analysis == null) return null;
    return RenamePlanner(
      analysis: analysis,
      tabs: tabs,
      changes: changes,
      root: root,
      disk: _disk,
    ).plan(found, caretPath: caretPath);
  }

  /// Whether no Dart file changed on disk since the server was asked for [found]. One that did can
  /// have a new use of the old name, which the plan does not know.
  bool isDiskAsAsked(CodeRenameFound found) => _disk.changes == found.diskChanges;

  /// The places jumps left: back and forward walk them.
  final CodeNavigationHistory history = CodeNavigationHistory();

  /// The caret of the active text tab as a document position; `null` without one.
  CodePlace? get _here {
    final document = tabs.active;
    if (document == null || document.kind != CodeDocumentKind.text) return null;
    final editing = document.editing;
    return (
      path: document.path,
      position: LspPosition(line: editing.caretLine, character: editing.selection.extentOffset),
    );
  }

  /// Opens [path] (at [at], a document position, when given) and records the place it leaves.
  ///
  /// Throws [io.PathNotFoundException] when the file does not exist; nothing is recorded then.
  Future<void> navigateTo(String path, {LspPosition? at}) async {
    final from = _here;
    await _openAt(path, at);
    if (from != null) history.record(from);
  }

  Future<void> _openAt(String path, LspPosition? at) =>
      tabs.open(path, line: at == null ? null : at.line + 1, column: at?.character ?? 0);

  /// Files [openAll] opens at most.
  static const int openAllLimit = 20;

  /// Opens the files of [rows], at most [openAllLimit], each once at its first row, shows the first
  /// of them and records the place it leaves. A file that is gone is skipped; `false`, with nothing
  /// recorded, when no file could be opened.
  Future<bool> openAll(List<CodeReference> rows) async {
    final from = _here;
    final first = await tabs.openAll(<CodePlace>[
      for (final row in firstOfEachFile(rows).take(openAllLimit))
        (path: row.path, position: LspPosition(line: row.line, character: row.column)),
    ]);
    if (first == null) return false;
    if (from != null) history.record(from);
    return true;
  }

  /// The rows of [locations] for the references list: each file read once (from its tab when it
  /// is open), files of the project first, then by path and line. For the uses of a class with the
  /// named [constructors], those that create an object come before all others.
  Future<List<CodeReference>> referencesFor(
    List<LspLocation> locations, {
    Set<String>? constructors,
  }) async {
    final labels = await this.labels;
    final lines = <String, List<String>>{};
    for (final path in locations.map((location) => location.path).toSet()) {
      final open = tabs.tabs.where((tab) => tab.path == path && tab.kind == CodeDocumentKind.text);
      final lineBreak = RegExp(r'\r\n|\r|\n');
      if (open.firstOrNull case final document?) {
        // The whole text, folded blocks included.
        lines[path] = document.editing.text.split(lineBreak);
        continue;
      }
      try {
        lines[path] = (await _files.read(path)).text.split(lineBreak);
      } on Object {
        lines[path] = const <String>[];
      }
    }
    final references = <CodeReference>[
      for (final location in locations)
        () {
          final fileLines = lines[location.path]!;
          final line = location.range.start.line;
          final raw = line < fileLines.length ? fileLines[line] : '';
          final indent = raw.length - raw.trimLeft().length;
          final column = location.range.start.character;
          final end = location.range.end.line == line ? location.range.end.character : raw.length;
          final text = raw.trim();
          final nameStart = (column - indent).clamp(0, text.length);
          final nameEnd = (end - indent).clamp(nameStart, text.length);
          return (
            path: location.path,
            label: p.isWithin(root, location.path)
                ? p.relative(location.path, from: root)
                : labels.labelFor(location.path),
            line: line,
            column: column,
            start: nameStart,
            end: nameEnd,
            text: text,
            created:
                constructors != null &&
                isCreation(text, start: nameStart, end: nameEnd, constructors: constructors),
          );
        }(),
    ];
    int rank(CodeReference reference) => p.isWithin(root, reference.path) ? 0 : 1;
    references.sort(
      (a, b) => a.created != b.created
          ? (a.created ? -1 : 1)
          : rank(a) != rank(b)
          ? rank(a).compareTo(rank(b))
          : a.path != b.path
          ? a.path.compareTo(b.path)
          : a.line.compareTo(b.line),
    );
    return references;
  }

  /// Goes to the place the last jump left; a place whose file is gone is skipped.
  Future<void> goBack() => _walk(history.back);

  /// Goes to the place [goBack] left.
  Future<void> goForward() => _walk(history.forward);

  Future<void> _walk(CodePlace? Function(CodePlace? current) move) async {
    var current = _here;
    for (var place = move(current); place != null; place = move(current)) {
      try {
        await _openAt(place.path, place.position);
        return;
      } on io.PathNotFoundException {
        // Gone: the next one, without keeping the place left again.
        current = null;
      }
    }
  }

  final Map<CodeDocument, CodeTabView> _views = <CodeDocument, CodeTabView>{};

  /// The find and scroll state of [document]'s tab: kept while the tab is open, so switching tabs,
  /// Chat, Both and Code, or projects brings it back as it was.
  CodeTabView viewOf(CodeDocument document) =>
      _views.putIfAbsent(document, () => CodeTabView(document));

  /// The tab of [old] shows [replacement] now, scrolled as it was, and with the keyboard only if the
  /// editor of [old] had it: the user can be typing somewhere else.
  void _onReplaced(CodeDocument old, CodeDocument replacement) {
    final view = _views[old];
    if (view == null) return;
    final next = _views.putIfAbsent(replacement, () => CodeTabView(replacement, scrolledAs: view));
    // Else its editor appears later, because the user goes to it.
    if (identical(replacement, tabs.active) && view.scroll.verticalScroller.hasClients) {
      next.takesFocus = view.hasKeyboard;
    }
  }

  /// Moves the keyboard to the editor of the active tab, which must be on screen; `false` when that
  /// tab has no editor or there is none.
  bool focusEditor() {
    final document = tabs.active;
    if (document == null || document.kind != CodeDocumentKind.text) return false;
    viewOf(document).focus.requestFocus();
    return true;
  }

  void _dropClosedViews() {
    final open = tabs.tabs.toSet();
    for (final document in _views.keys.where((document) => !open.contains(document)).toList()) {
      _views.remove(document)?.dispose();
    }
  }

  /// Stops both and closes the files without saving; the analysis stops in the background.
  void dispose() => close().ignore();

  /// [dispose], completing when the analysis server has stopped too and a change that is being made
  /// has ended.
  Future<void> close() async {
    _closed = true;
    _sleepTimer?.cancel();
    _closingLabels?.removeListener(_showLabels);
    tabs
      ..removeListener(_dropClosedViews)
      ..removeListener(_syncAnalysis)
      ..removeListener(_followShown)
      ..removeListener(_revealActive);
    for (final MapEntry(key: document, value: (_, listener)) in _analyzed.entries) {
      document.editing.removeListener(listener);
    }
    _analyzed.clear();
    await _diagnostics?.cancel();
    await _firstAnalyses?.cancel();
    await _labelled?.cancel();
    _filesWithErrors.dispose();
    for (final view in _views.values) {
      view.dispose();
    }
    _views.clear();
    tree.dispose();
    final changed = changes.idle;
    changes.dispose();
    renames.dispose();
    tabs.dispose();
    history.dispose();
    await changed;
    await _analysis?.dispose();
  }
}

/// {@template code_tab_view}
/// What the editor of one tab keeps besides the text: the find panel, the scroll position and the
/// keyboard focus.
/// {@endtemplate}
final class CodeTabView {
  /// {@macro code_tab_view}
  ///
  /// With [scrolledAs] the code begins where that view is scrolled to, also when the caret is
  /// somewhere else.
  CodeTabView(CodeDocument document, {CodeTabView? scrolledAs})
    : find = CodeFindController(document.editing),
      scroll = CodeScrollController(
        verticalScroller: _scrolledAs(scrolledAs?.scroll.verticalScroller),
        horizontalScroller: _scrolledAs(scrolledAs?.scroll.horizontalScroller),
      ),
      focus = FocusNode(),
      // A view that is not shown has forgotten where it was scrolled to.
      keptPlace = scrolledAs != null && scrolledAs.scroll.verticalScroller.hasClients
          ? document.editing.selection
          : null;

  static ScrollController _scrolledAs(ScrollController? other) => ScrollController(
    initialScrollOffset: switch (other) {
      null => 0,
      ScrollController(hasClients: true, :final position) when position.hasPixels =>
        position.pixels,
      ScrollController(:final initialScrollOffset) => initialScrollOffset,
    },
  );

  /// The find panel's state.
  final CodeFindController find;

  /// The scroll position.
  final CodeScrollController scroll;

  /// The editor's focus.
  final FocusNode focus;

  /// While the caret is here, the next editor of this view does not scroll to it; `null` once there
  /// was one.
  CodeLineSelection? keptPlace;

  /// Whether the next editor of this view takes the focus, when it appears in place of one that had
  /// it or had not; `null` once there was one, and for an editor the user goes to.
  bool? takesFocus;

  /// Whether typing goes to the editor, or will once the window is active again: until then nothing
  /// in it has the focus, but every scope remembers the way back.
  bool get hasKeyboard {
    if (focus.hasFocus) return true;
    final root = FocusManager.instance.rootScope;
    if (FocusManager.instance.primaryFocus != root) return false;
    var node = focus;
    while (node != root) {
      final scope = node.enclosingScope;
      if (scope == null || scope.focusedChild != node) return false;
      node = scope;
    }
    return true;
  }

  /// Frees them.
  void dispose() {
    find.dispose();
    scroll.verticalScroller.dispose();
    scroll.horizontalScroller.dispose();
    focus.dispose();
  }
}

/// {@template code_view_registry}
/// The Code view of every project opened in this run, kept while the app runs so switching
/// projects keeps their tabs, and the app-wide count of unsaved files.
/// {@endtemplate}
final class CodeViewRegistry extends ChangeNotifier implements IUnsavedFiles {
  /// {@macro code_view_registry}
  CodeViewRegistry({required this._files, required this._state, this._analysisFor, this._snippets});

  final ICodeFilesRepository _files;
  final ICodeViewStateRepository _state;

  /// Makes the Dart analysis of a project's folder; none when `null`.
  final IDartAnalysisRepository Function(String root)? _analysisFor;

  /// The snippets of the completion lists; none when `null`.
  final ISnippetsRepository? _snippets;

  /// Whether saving a Dart file formats it first; the workspace scope points it at the app's
  /// setting.
  bool Function() formatOnSave = () => true;

  /// Whether the built-in snippets are offered while typing; the workspace scope points it at the
  /// app's setting.
  bool Function() builtinSnippets = () => true;

  /// Whether the Dart files show closing labels; the workspace scope sets it to the app's setting.
  final ValueNotifier<bool> closingLabels = ValueNotifier<bool>(true);
  final Map<int, CodeWorkspace> _workspaces = <int, CodeWorkspace>{};

  /// The Code view of [projectId] if one was made in this run.
  CodeWorkspace? existing(int projectId) => _workspaces[projectId];

  /// The Code view of [projectId] in the folder [root], made on first use; a project whose
  /// folder changed gets a new one.
  CodeWorkspace workspaceFor({required int projectId, required String root}) {
    final existing = _workspaces[projectId];
    if (existing != null && existing.root == root) return existing;
    if (existing != null) _close(existing);
    final workspace = CodeWorkspace(
      projectId: projectId,
      root: root,
      files: _files,
      state: _state,
      analysis: _analysisFor?.call(root),
      snippets: _snippets,
      formatOnSave: () => formatOnSave(),
      builtinSnippets: () => builtinSnippets(),
      closingLabels: closingLabels,
    );
    workspace.tabs.addListener(_onTabs);
    return _workspaces[projectId] = workspace;
  }

  int _lastCount = 0;

  void _onTabs() {
    final count = this.count();
    if (count == _lastCount) return;
    _lastCount = count;
    notifyListeners();
  }

  @override
  int count({int? projectId}) => projectId != null
      ? _workspaces[projectId]?.tabs.unsavedCount ?? 0
      : _workspaces.values.fold(0, (sum, workspace) => sum + workspace.tabs.unsavedCount);

  @override
  Future<bool> saveAll({int? projectId}) async {
    var all = true;
    for (final workspace in <CodeWorkspace>[
      if (projectId == null) ..._workspaces.values else ?_workspaces[projectId],
    ]) {
      if (!await workspace.tabs.saveAll()) all = false;
    }
    return all;
  }

  @override
  void discard(int projectId) {
    final workspace = _workspaces.remove(projectId);
    if (workspace == null) return;
    _close(workspace);
    _onTabs();
  }

  void _close(CodeWorkspace workspace) {
    workspace.tabs.removeListener(_onTabs);
    workspace.dispose();
  }

  /// Closes every workspace and waits for their analysis servers to stop (the app quits).
  Future<void> close() async {
    final workspaces = _workspaces.values.toList();
    _workspaces.clear();
    await Future.wait(<Future<void>>[for (final workspace in workspaces) _closeAsync(workspace)]);
  }

  Future<void> _closeAsync(CodeWorkspace workspace) {
    workspace.tabs.removeListener(_onTabs);
    return workspace.close();
  }

  @override
  void dispose() {
    _workspaces.values.forEach(_close);
    _workspaces.clear();
    closingLabels.dispose();
    super.dispose();
  }
}
