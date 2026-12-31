import 'dart:io' as io;
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/pane_divider.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_code_agent/code_view/widgets/code_analysis_footer.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_explorer.dart';
import 'package:flutter_code_agent/code_view/widgets/code_field_overlay.dart';
import 'package:flutter_code_agent/code_view/widgets/code_file_bars.dart';
import 'package:flutter_code_agent/code_view/widgets/code_references_dialog.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_dialog.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_notice.dart';
import 'package:flutter_code_agent/code_view/widgets/code_tab_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// {@template code_view}
/// The Code view of one project, beside the chat or in place of it: the explorer, a divider that
/// sets its width, the tabs and the editor. ⌘S saves and ⌘W closes the tab.
/// {@endtemplate}
class CodeView extends StatefulWidget {
  /// {@macro code_view}
  const CodeView({
    required this.workspace,
    required this.onOpenExternally,
    this.onReveal,
    this.showExplorer = true,
    this.explorerMaxWidth,
    this.autofocus = true,
    this.focusNode,
    super.key,
  });

  /// The project's explorer and tabs.
  final CodeWorkspace workspace;

  /// Opens a path in the system's default app.
  final ValueChanged<String> onOpenExternally;

  /// Shows a path in Finder; without it the menus do not offer that.
  final ValueChanged<String>? onReveal;

  /// Whether the explorer is shown; without room for it the editor has the whole width.
  final bool showExplorer;

  /// The widest the explorer can be dragged in the room there is now; `null` for no limit.
  final ValueGetter<double>? explorerMaxWidth;

  /// Whether the file the view appears with takes the focus. A file opened later always does.
  final bool autofocus;

  /// Focus of the whole view, for when it shows no editor.
  final FocusScopeNode? focusNode;

  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  CodeWorkspace get _workspace => widget.workspace;

  /// The short name of a file outside the project, once the project's package names are read: the
  /// tooltips of read-only tabs.
  String Function(String path)? _packageLabel;

  /// Whether an editor that appears takes the focus (see [CodeView.autofocus]).
  late bool _autofocus = widget.autofocus;

  /// The room the messages of renames take at the bottom.
  final ValueNotifier<double> _noticesRoom = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _loadLabels();
  }

  @override
  void didUpdateWidget(CodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.workspace, widget.workspace)) {
      _packageLabel = null;
      _loadLabels();
    }
  }

  @override
  void dispose() {
    _noticesRoom.dispose();
    super.dispose();
  }

  void _loadLabels() {
    final workspace = _workspace;
    workspace.labels.then((labels) {
      if (!mounted || !identical(workspace, _workspace)) return;
      setState(() => _packageLabel = labels.labelFor);
    }).ignore();
  }

  String _labelFor(CodeDocument document) => document.readOnly
      ? _packageLabel?.call(document.path) ?? document.path
      : p.relative(document.path, from: _workspace.root);

  Future<void> _open(String path) async {
    _autofocus = true;
    try {
      await _workspace.tabs.open(path);
    } on io.PathNotFoundException {
      // Gone since the explorer listed it; the explorer drops it with the change.
    }
  }

  /// Saves [document] (the active one by default); a file changed on disk asks first.
  Future<void> _save([CodeDocument? document]) async {
    final target = document ?? _workspace.tabs.active;
    if (target == null) return;
    try {
      await _workspace.tabs.save(target);
    } on FileChangedOnDiskException {
      if (!mounted) return;
      final localization = Localization.of(context);
      final overwrite = await _ask<bool>(
        title: localization.codeOverwriteQuestion,
        answers: <(bool?, String)>[(null, localization.cancel), (true, localization.codeOverwrite)],
      );
      if (overwrite ?? false) await _workspace.tabs.save(target, overwrite: true);
    }
  }

  /// Closes [document] (the active one by default); unsaved edits ask first.
  Future<void> _close([CodeDocument? document]) async {
    final target = document ?? _workspace.tabs.active;
    if (target == null) return;
    if (_workspace.tabs.close(target.path)) return;
    final localization = Localization.of(context);
    final answer = await _ask<_CloseAnswer>(
      title: localization.codeSaveQuestion(p.basename(target.path)),
      answers: <(_CloseAnswer?, String)>[
        (null, localization.cancel),
        (_CloseAnswer.discard, localization.codeDontSave),
        (_CloseAnswer.save, localization.save),
      ],
    );
    switch (answer) {
      case _CloseAnswer.save:
        await _save(target);
        if (!target.dirty) _workspace.tabs.close(target.path);
      case _CloseAnswer.discard:
        _workspace.tabs.close(target.path, discard: true);
      case null:
        break;
    }
  }

  /// Opens what a click, F12 or ⇧F12 found: one place directly unless it is always a list, several
  /// through the list; `false` when the chosen files are gone.
  Future<bool> _jump(CodeJump jump) async {
    if (!jump.alwaysList && jump.locations.length == 1) {
      final location = jump.locations.single;
      try {
        await _workspace.navigateTo(location.path, at: location.range.start);
        return true;
      } on io.PathNotFoundException {
        return false;
      }
    }
    final workspace = _workspace;
    final asked = workspace.tabs.active;
    final rows = await workspace.referencesFor(jump.locations, constructors: jump.constructors);
    // The user went on while the files were read. The jump itself hears of another tab only with
    // the next frame.
    if (!mounted || !jump.isCurrent() || !identical(asked, workspace.tabs.active)) return true;
    final localization = Localization.of(context);
    final chosen = await showCodeReferences(
      context,
      title: switch (jump.kind) {
        CodeJumpKind.definitions => localization.codeDefinitionsTitle(jump.name, rows.length),
        CodeJumpKind.typeDefinitions => localization.codeClassesTitle(jump.name, rows.length),
        CodeJumpKind.references => localization.codeReferencesTitle(jump.name, rows.length),
      },
      references: rows,
      grouped: jump.constructors != null,
    );
    return chosen == null || await workspace.openAll(chosen);
  }

  /// Prepares the rename [found] in the tab [document]; gives what goes on with it.
  Future<VoidCallback?> _planRename(CodeDocument document, CodeRenameFound found) async {
    final workspace = _workspace;
    final plan = await workspace.planRename(found, caretPath: document.path);
    if (!mounted || !_isUserIn(workspace, document) || !found.isCurrent()) return null;
    if (plan == null) return workspace.renames.sayOutdated;
    return () => _rename(workspace, document, found, plan).ignore();
  }

  /// Makes the rename of [plan]. When more than the text of [document] changes, or there is a
  /// warning, the list asks first.
  Future<void> _rename(
    CodeWorkspace workspace,
    CodeDocument document,
    CodeRenameFound found,
    RenamePlan plan,
  ) async {
    if (!mounted) return;
    var renameFile = false;
    if (plan.needsList) {
      final answer = await showRenameList(context, plan, root: workspace.root);
      if (answer == null || !mounted || !identical(workspace, _workspace)) return;
      // An agent wrote meanwhile.
      if (!found.isCurrent() || !workspace.isDiskAsAsked(found)) {
        return workspace.renames.sayOutdated();
      }
      renameFile = answer.renameFile;
    }
    await workspace.renames.make(plan, renameFile: renameFile, shown: document.path);
  }

  /// Whether the code of [document] is still shown and nothing else in the app has the focus. When
  /// the window loses it, the user can come back to the answer.
  bool _isUserIn(CodeWorkspace workspace, CodeDocument document) =>
      identical(workspace, _workspace) &&
      identical(document, workspace.tabs.active) &&
      (workspace.viewOf(document).focus.hasFocus || isFocusNowhere);

  /// A question with [answers] as buttons, the last one the default.
  Future<T?> _ask<T>({required String title, required List<(T?, String)> answers}) => showDialog<T>(
    context: context,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
      content: Text(title),
      actions: <Widget>[
        for (final (index, (value, label)) in answers.indexed)
          if (index == answers.length - 1)
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(value),
              child: Text(label),
            )
          else
            TextButton(onPressed: () => Navigator.of(context).pop(value), child: Text(label)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => _save().ignore(),
      const SingleActivator(LogicalKeyboardKey.keyW, meta: true): () => _close().ignore(),
      const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
          _workspace.goBack().ignore(),
      const SingleActivator(LogicalKeyboardKey.minus, control: true, shift: true): () =>
          _workspace.goForward().ignore(),
    },
    child: FocusScope(
      node: widget.focusNode,
      child: ListenableBuilder(
        listenable: _workspace.tabs,
        builder: (context, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.showExplorer) ...<Widget>[
              SizedBox(
                width: _workspace.tabs.explorerWidth,
                child: CodeExplorer(
                  tree: _workspace.tree,
                  active: _workspace.tabs.active?.path,
                  onOpenFile: (path) => _open(path).ignore(),
                  onOpenExternally: widget.onOpenExternally,
                  onReveal: widget.onReveal,
                  filesWithErrors: _workspace.analysis == null ? null : _workspace.filesWithErrors,
                ),
              ),
              PaneDivider(
                key: const ValueKey<String>('code-explorer-divider'),
                onDrag: (delta) => _workspace.tabs.setExplorerWidth(
                  math.min(
                    _workspace.tabs.explorerWidth + delta,
                    widget.explorerMaxWidth?.call() ?? double.infinity,
                  ),
                ),
              ),
            ],
            Expanded(child: _buildEditorArea(context)),
          ],
        ),
      ),
    ),
  );

  Widget _buildEditorArea(BuildContext context) {
    final tabs = _workspace.tabs;
    final active = tabs.active;
    if (active == null) {
      final localization = Localization.of(context);
      return _withNotices(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          // With no editor to click into, a click gives the keyboard to the pane.
          onTap: () => FocusScope.of(context, createDependency: false).requestFocus(),
          child: Center(
            child: Text(
              widget.showExplorer
                  ? localization.codeEmptyHint
                  : localization.codeEmptyHintNoExplorer,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.muted),
            ),
          ),
        ),
      );
    }
    // The first file is on screen after this frame: the next one was opened by the user.
    if (!_autofocus) WidgetsBinding.instance.addPostFrameCallback((_) => _autofocus = true);
    final view = _workspace.viewOf(active);
    if (view.keptPlace != null || view.takesFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => view
          ..keptPlace = null
          ..takesFocus = null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CodeTabBar(
          tabs: tabs.tabs,
          active: active,
          labelFor: _labelFor,
          history: _workspace.history,
          onBack: () => _workspace.goBack().ignore(),
          onForward: () => _workspace.goForward().ignore(),
          onActivate: (document) => tabs.activate(document.path),
          onClose: (document) => _close(document).ignore(),
          onOpenExternally: widget.onOpenExternally,
          root: _workspace.root,
          onReveal: widget.onReveal,
        ),
        if (active.changedOnDisk) CodeConflictBar(document: active),
        if (active.kind == CodeDocumentKind.text && active.error != null)
          CodeErrorLine(message: active.error!),
        Expanded(
          child: _withNotices(switch (active.kind) {
            CodeDocumentKind.text => CodeEditorView(
              key: ObjectKey(active),
              document: active,
              find: view.find,
              scroll: view.scroll,
              focus: view.focus,
              autofocus: view.takesFocus ?? _autofocus,
              revealCaret: view.keptPlace != active.editing.selection,
              onSave: () => _save(active).ignore(),
              analysis: _workspace.analysis,
              onJump: _jump,
              onRename: (found) => _planRename(active, found),
              changes: _workspace.changes,
              onUndo: (change, {required redo}) =>
                  _workspace.renames.undo(change, redo: redo, shown: active),
              messageInset: _noticesRoom,
            ),
            CodeDocumentKind.image => CodeImageView(path: active.path),
            CodeDocumentKind.notText ||
            CodeDocumentKind.tooLarge ||
            CodeDocumentKind.unreadable => CodeNotOpenable(
              document: active,
              onOpenExternally: () => widget.onOpenExternally(active.path),
            ),
          }),
        ),
        if (_workspace.analysis case final analysis? when isAnalyzedFile(active.path))
          CodeAnalysisFooter(status: analysis.status, onRestart: () => analysis.restart().ignore()),
      ],
    );
  }

  /// [content] with the messages of renames over its bottom.
  Widget _withNotices(Widget content) => Stack(
    fit: StackFit.expand,
    children: <Widget>[
      content,
      Positioned(
        left: 0,
        right: 0,
        bottom: 12,
        child: CodeRenameNoticeView(
          renames: _workspace.renames,
          root: _workspace.root,
          room: _noticesRoom,
          onUndo: (change) =>
              _workspace.renames.undo(change, redo: false, shown: _workspace.tabs.active).ignore(),
        ),
      ),
    ],
  );
}

enum _CloseAnswer { save, discard }
