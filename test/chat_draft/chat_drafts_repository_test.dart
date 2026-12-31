import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_draft/controller/chat_draft_controller.dart';
import 'package:flutter_code_agent/chat_draft/data/chat_drafts_repository.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_image.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Repository implements IChatDraftsRepository {
  ChatDraft kept = ChatDraft.empty;
  Exception? error;
  final List<String> written = <String>[];
  final List<String> held = <String>[];

  @override
  void hold(int sessionId, ChatDraft draft) => held.add(draft.text);

  @override
  Future<void> close() async {}

  @override
  Future<ChatDraft> read(int sessionId) async => error == null ? kept : throw error!;

  @override
  Future<void> write(int sessionId, ChatDraft draft) async {
    if (error case final error?) throw error;
    written.add(draft.text);
  }
}

void main() {
  group('ChatDraftsRepositoryImpl', () {
    late AppDatabase database;
    late ChatDraftsRepositoryImpl repository;
    late int chat;

    setUp(() async {
      database = AppDatabase(NativeDatabase.memory());
      repository = ChatDraftsRepositoryImpl(database: database);
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/work/shop', name: 'shop'));
      chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
    });

    tearDown(() => database.close());

    final image = ComposerImage(
      name: 'a.png',
      mimeType: 'image/png',
      bytes: Uint8List(3),
      thumbnail: Uint8List(1),
    );
    const file = ComposerFile(path: '/tmp/a.txt');

    test('keeps the text over a restart, images and files until then', () async {
      expect(await repository.read(chat), ChatDraft.empty);
      final draft = ChatDraft(text: ' half a\n', images: [image], files: const [file]);
      await repository.write(chat, draft);
      expect(await repository.read(chat), draft);

      final restarted = ChatDraftsRepositoryImpl(database: database);
      expect(await restarted.read(chat), const ChatDraft(text: ' half a\n'));
    });

    test('keeps what was put aside, also with an empty field', () async {
      final draft = ChatDraft(
        aside: ChatDraft(text: 'later', images: [image]),
      );
      await repository.write(chat, draft);
      expect(await repository.read(chat), draft);
      final restarted = ChatDraftsRepositoryImpl(database: database);
      expect(await restarted.read(chat), const ChatDraft(aside: ChatDraft(text: 'later')));

      await repository.write(
        chat,
        ChatDraft(
          text: 'now',
          aside: ChatDraft(images: [image]),
        ),
      );
      expect((await repository.read(chat)).aside, ChatDraft(images: [image]));
      await repository.write(chat, ChatDraft.empty);
      expect(await repository.read(chat), ChatDraft.empty);
    });

    test('an empty draft takes away what was kept', () async {
      await repository.write(chat, ChatDraft(text: 'a', images: [image]));
      await repository.write(chat, const ChatDraft(text: ' \n'));
      expect(await repository.read(chat), ChatDraft.empty);
      expect(await database.select(database.chatDraftsTable).get(), isEmpty);
    });

    test('images without a text are kept', () async {
      await repository.write(chat, ChatDraft(images: [image]));
      expect((await repository.read(chat)).images, [image]);
    });

    test('a deleted chat keeps nothing and fails nothing', () async {
      await database.delete(database.sessionsTable).go();
      await repository.write(chat, ChatDraft(text: 'a', images: [image]));
      expect(await repository.read(chat), ChatDraft.empty);
      await repository.write(chat, ChatDraft(images: [image]));
      expect(await repository.read(chat), ChatDraft.empty);
    });

    test('the images of a chat deleted later go with the next ones', () async {
      final project = await database.select(database.projectsTable).getSingle();
      final other = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project.id, agentId: 'claude'));
      await repository.write(chat, ChatDraft(images: [image]));
      await (database.delete(database.sessionsTable)..where((s) => s.id.equals(chat))).go();
      await repository.write(other, ChatDraft(images: [image]));
      expect(await repository.read(chat), ChatDraft.empty);
      expect((await repository.read(other)).images, [image]);
    });

    test('what is held is written when the app closes, and nothing after it', () async {
      repository.hold(chat, const ChatDraft(text: 'half'));
      expect(await repository.read(chat), ChatDraft.empty);
      await repository.close();
      expect(await repository.read(chat), const ChatDraft(text: 'half'));
      await repository.write(chat, const ChatDraft(text: 'late'));
      expect(await repository.read(chat), const ChatDraft(text: 'half'));
    });

    test('what was written is held no more', () async {
      repository.hold(chat, const ChatDraft(text: 'a'));
      await repository.write(chat, const ChatDraft(text: 'ab'));
      await repository.close();
      expect(await repository.read(chat), const ChatDraft(text: 'ab'));
    });
  });

  group('ChatDraftController', () {
    late _Repository repository;
    late ChatDraftController controller;

    ChatDraftController create() => ChatDraftController(
      repository: repository,
      sessionId: 1,
      delay: const Duration(milliseconds: 20),
    );

    setUp(() {
      repository = _Repository();
      controller = create();
    });

    tearDown(() {
      if (!controller.isDisposed) controller.dispose();
    });

    test('writes once after a pause', () async {
      controller
        ..save(const ChatDraft(text: 'a'))
        ..save(const ChatDraft(text: 'ab'));
      expect(repository.held, <String>['a', 'ab']);
      expect(repository.written, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(repository.written, <String>['ab']);
    });

    test('writes what is left when it is disposed', () {
      controller
        ..save(const ChatDraft(text: 'a'))
        ..dispose();
      expect(repository.written, <String>['a']);
    });

    test('does not write what is there already', () async {
      repository.kept = const ChatDraft(text: 'a');
      controller.load();
      await pumpEventQueue();
      expect(controller.state, const ChatDraftState.loaded(ChatDraft(text: 'a')));
      controller
        ..save(const ChatDraft(text: 'a'))
        ..flush();
      expect(repository.written, isEmpty);
    });

    test('a failure is no failure of the chat', () async {
      repository.error = Exception('disk');
      controller.load();
      await pumpEventQueue();
      expect(controller.state, const ChatDraftState.loaded(ChatDraft.empty));
      controller
        ..save(const ChatDraft(text: 'a'))
        ..flush();
      await pumpEventQueue();
    });
  });
}
