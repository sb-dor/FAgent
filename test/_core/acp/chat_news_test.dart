import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/acp/chat_news.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// What is told after [steps] of chat 1, each `(from, to)`, with [pause] between them.
  List<SessionStatus> toldOf(
    List<(SessionStatus, SessionStatus)> steps, {
    Duration pause = Duration.zero,
  }) => fakeAsync((async) {
    final told = <SessionStatus>[];
    final news = ChatNews(onNews: (sessionId, status) => told.add(status));
    for (final (from, to) in steps) {
      news.add((sessionId: 1, from: from, to: to));
      async.elapse(pause);
    }
    async.elapse(const Duration(seconds: 1));
    news.dispose();
    return told;
  });

  test('a finished turn, also when its agent is shut down right after it', () {
    expect(toldOf([(SessionStatus.running, SessionStatus.idle)]), [SessionStatus.idle]);
    expect(
      toldOf([
        (SessionStatus.running, SessionStatus.idle),
        (SessionStatus.idle, SessionStatus.cold),
      ]),
      [SessionStatus.idle],
    );
  });

  test('not a turn that the next one follows at once', () {
    expect(
      toldOf([
        (SessionStatus.running, SessionStatus.idle),
        (SessionStatus.idle, SessionStatus.running),
      ], pause: const Duration(milliseconds: 100)),
      isEmpty,
    );
  });

  test('a request and a failure', () {
    expect(
      toldOf([
        (SessionStatus.running, SessionStatus.awaitingPermission),
        (SessionStatus.running, SessionStatus.error),
      ]),
      [SessionStatus.awaitingPermission, SessionStatus.error],
    );
  });

  test('not what the user did, nor a chat that only got ready', () {
    expect(
      toldOf([
        (SessionStatus.cancelling, SessionStatus.idle),
        (SessionStatus.creating, SessionStatus.idle),
        (SessionStatus.cold, SessionStatus.error),
      ]),
      isEmpty,
    );
  });

  test('nothing is told after it is disposed', () {
    fakeAsync((async) {
      final told = <int>[];
      ChatNews(onNews: (sessionId, _) => told.add(sessionId))
        ..add((sessionId: 1, from: SessionStatus.running, to: SessionStatus.idle))
        ..dispose();
      async.elapse(const Duration(seconds: 1));
      expect(told, isEmpty);
    });
  });
}
