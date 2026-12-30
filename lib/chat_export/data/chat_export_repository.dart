import 'dart:io';

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_event_store.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:flutter_code_agent/chat_export/models/chat_markdown.dart';
import 'package:meta/meta.dart';

/// {@template export_names}
/// The words of the page that are in the language of the app.
/// {@endtemplate}
@immutable
final class ExportNames {
  /// {@macro export_names}
  const ExportNames({required this.user, required this.agent, required this.untitled});

  /// Heading of the user's messages.
  final String user;

  /// Heading of the agent's messages.
  final String agent;

  /// Title of a chat without one.
  final String untitled;
}

/// Takes chats out of the app.
abstract interface class IChatExportRepository {
  /// Chat [sessionId] as a page of Markdown.
  Future<String> markdown(int sessionId, ExportNames names);

  /// The name of a file for the chat named [title].
  String fileName(String title);

  /// Writes [text] to the file at [path], in place of what is there.
  Future<void> save(String path, String text);
}

/// [IChatExportRepository] over the journals of the chats.
final class ChatExportRepositoryImpl implements IChatExportRepository {
  /// Creates the repository; [home] is the user's home folder.
  ChatExportRepositoryImpl({required this._database, required this._hub, required this._home});

  final AppDatabase _database;
  final AgentHub _hub;
  final String? _home;

  @override
  Future<String> markdown(int sessionId, ExportNames names) async {
    final chat = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    final project = await (_database.select(
      _database.projectsTable,
    )..where((project) => project.id.equals(chat.projectId))).getSingle();
    // The open chat has frames that are not written yet; the others need not be opened.
    final store =
        _hub.opened(sessionId)?.store ?? await SessionEventStore.open(_database, sessionId);
    return chatMarkdown(
      ChatTranscript.fold(store.events),
      title: chat.title.isEmpty ? names.untitled : chat.title,
      user: names.user,
      agent: names.agent,
      projectRoot: project.path,
      home: _home,
    );
  }

  @override
  String fileName(String title) => markdownFileName(title, home: _home);

  @override
  Future<void> save(String path, String text) => File(path).writeAsString(text);
}
