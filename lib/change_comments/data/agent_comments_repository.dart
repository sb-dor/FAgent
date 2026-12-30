import 'dart:async';

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/models/find_line.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:path/path.dart' as p;

/// A comment the agent left on a change of chat [sessionId], in that chat or beside it.
typedef AgentComment = ({int sessionId, ChangeComment comment});

/// Why a comment of the agent has no line to stand at. [message] is for the agent.
final class NoLineException implements Exception {
  /// Creates the exception.
  const NoLineException(this.message);

  /// What went wrong, and what to do about it.
  final String message;

  @override
  String toString() => message;
}

/// What the agents say about the lines of the changes when they review them.
abstract interface class IAgentCommentsRepository {
  /// The comments as they are left. Ends when the subscription is cancelled.
  Stream<AgentComment> comments();

  /// Leaves [text] at the last line of [code] in the changes chat [sessionId] made to the file
  /// [path], absolute or in the folder of the chat.
  ///
  /// What is found in a side question belongs to the chat it is beside, whose changes the user sees.
  ///
  /// Throws [NoLineException] when there is no such line, or when it cannot tell which one is meant.
  Future<void> add(
    int sessionId, {
    required String path,
    required String code,
    required String text,
  });
}

/// Finds the lines in the journals of the chats.
final class AgentCommentsRepositoryImpl implements IAgentCommentsRepository {
  /// Creates the repository.
  AgentCommentsRepositoryImpl({required this._hub, required this._database});

  final AgentHub _hub;
  final AppDatabase _database;
  final Set<StreamController<AgentComment>> _listeners = <StreamController<AgentComment>>{};

  @override
  Stream<AgentComment> comments() {
    final controller = StreamController<AgentComment>();
    controller
      ..onListen = () {
        _listeners.add(controller);
      }
      ..onCancel = () {
        _listeners.remove(controller);
        if (!controller.isClosed) controller.close().ignore();
      };
    return controller.stream;
  }

  @override
  Future<void> add(
    int sessionId, {
    required String path,
    required String code,
    required String text,
  }) async {
    final live = await _hub.session(sessionId);
    final files = collectChanges(ChatTranscript.fold(live.store.events), projectRoot: live.cwd);
    final wanted = p.normalize(p.join(live.cwd, path));
    final file = files.where((it) => it.path == wanted || it.resolvedPath == wanted).firstOrNull;
    if (file == null) {
      throw NoLineException(
        'This chat has not changed $path. The files it changed: '
        '${files.isEmpty ? 'none' : files.map((it) => _shown(it.path, live.cwd)).join(', ')}',
      );
    }
    if (file.diffs.isEmpty) {
      throw NoLineException(
        '$path was changed by a command, so the app has no diff to put the comment on. '
        'Say it in your answer instead.',
      );
    }
    switch (await findLine(file, code)) {
      case LineFound(:final place, :final excerpt):
        final chat = await (_database.select(
          _database.sessionsTable,
        )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
        final comment = ChangeComment(place: place, excerpt: excerpt, text: text, isOfAgent: true);
        for (final listener in _listeners.toList()) {
          listener.add((sessionId: chat?.sideOf ?? sessionId, comment: comment));
        }
      case LineAmbiguous(:final count):
        throw NoLineException(
          'The change has this code $count times. Give more of the lines before it.',
        );
      case LineNotFound():
        throw NoLineException(
          'No change of this chat to $path has this code. Give whole lines as they are in the '
          'change, without + and -; code the chat did not touch cannot be commented on.',
        );
    }
  }

  static String _shown(String path, String root) =>
      p.isWithin(root, path) ? p.relative(path, from: root) : path;
}
