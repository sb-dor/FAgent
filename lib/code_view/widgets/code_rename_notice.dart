import 'package:flutter/rendering.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/project_renames.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_message.dart';
import 'package:flutter_code_agent/code_view/widgets/code_message.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

/// What [message] says about files in the project at [root].
String renameMessageText(
  GeneratedLocalization localization,
  RenameMessage message, {
  required String root,
}) {
  switch (message) {
    case RenameOutdated():
      return localization.codeRenameChanged;
    case RenameDone(:final places, :final files, :final unsaved):
      final done = localization.codeRenameDone(places, files);
      return unsaved == 0 ? done : '$done. ${localization.codeRenameUnsaved(unsaved)}';
    case RenameUndone(:final files, :final isRedo):
      return isRedo ? localization.codeRenameRedone(files) : localization.codeRenameUndone(files);
    case RenameRefused(:final refusal, :final isUndo):
      switch (refusal) {
        case WriteFailed(:final path, :final notPutBack) when notPutBack.isNotEmpty:
          // These have to be found and corrected by hand.
          final file = p.relative(path, from: root);
          final files = _listOf(<String>[
            for (final path in notPutBack) p.relative(path, from: root),
          ], most: 10);
          return isUndo
              ? localization.codeRenameHalfUndone(file, files)
              : localization.codeRenameHalfDone(file, files);
        case FileExists(:final path) || WriteFailed(:final path, changedMeanwhile: true):
          return localization.codeRenameNotUndone(p.basename(path));
        case WriteFailed(:final path):
          final file = p.basename(path);
          return isUndo
              ? localization.codeRenameNotUndoneWrite(file)
              : localization.codeRenameNotWritten(file);
        case FilesChanged(:final paths):
          return localization.codeRenameNotUndone(_listOf(paths.map(p.basename).toList(), most: 3));
      }
  }
}

/// The [names] in one line, at [most] so many.
String _listOf(List<String> names, {required int most}) =>
    '${names.take(most).join(', ')}${names.length > most ? '…' : ''}';

/// {@template code_rename_notice_view}
/// What [renames] has to say, at the bottom of the code whatever tab is shown. A click on it leaves
/// the focus where it is.
/// {@endtemplate}
class CodeRenameNoticeView extends StatelessWidget {
  /// {@macro code_rename_notice_view}
  const CodeRenameNoticeView({
    required this.renames,
    required this.root,
    required this.room,
    required this.onUndo,
    super.key,
  });

  /// The renames of the project.
  final ProjectRenames renames;

  /// The project's folder; the paths are relative to it.
  final String root;

  /// Gets the height the messages take, with the gap to what is above them, after each layout: 0
  /// without one.
  final ValueNotifier<double> room;

  /// Takes this rename back.
  final ValueChanged<ProjectChange> onUndo;

  static const double _gap = 6;
  static const double _buttonHeight = 24;

  @override
  Widget build(BuildContext context) => CodeEditorTapRegion(
    child: _RoomReporter(
      room: room,
      child: ListenableBuilder(
        listenable: renames,
        builder: (context, _) {
          final localization = Localization.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: _gap,
            children: <Widget>[
              // Above the others, which stay where they are when it goes.
              if (renames.undone case final undone?)
                CodeMessage(text: renameMessageText(localization, undone, root: root)),
              if (renames.failure case final failure?)
                CodeMessage(
                  text: renameMessageText(localization, failure, root: root),
                  icon: Icon(Icons.error_outline_rounded, size: 16, color: context.colors.danger),
                  action: IconButton(
                    onPressed: renames.closeFailure,
                    tooltip: localization.close,
                    iconSize: 14,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(_buttonHeight),
                      minimumSize: Size.zero,
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: Icon(Icons.close, color: context.colors.muted),
                  ),
                ),
              if (renames.message case final message?)
                CodeMessage(
                  text: renameMessageText(localization, message, root: root),
                  action: switch (message) {
                    RenameDone(:final change) => TextButton(
                      onPressed: () => onUndo(change),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, _buttonHeight),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      child: Text(localization.codeRenameUndo),
                    ),
                    RenameOutdated() || RenameUndone() || RenameRefused() => null,
                  },
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// Tells [room] how high its child is.
class _RoomReporter extends SingleChildRenderObjectWidget {
  const _RoomReporter({required this.room, required super.child});

  final ValueNotifier<double> room;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRoomReporter(room);

  @override
  void updateRenderObject(BuildContext context, _RenderRoomReporter renderObject) =>
      renderObject.room = room;
}

class _RenderRoomReporter extends RenderProxyBox {
  _RenderRoomReporter(this.room);

  ValueNotifier<double> room;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    // Whoever listens cannot be built during the layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) room.value = height == 0 ? 0 : height + CodeRenameNoticeView._gap;
    });
  }
}
