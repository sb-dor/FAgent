import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';

/// Orders [projects] the way the sidebar shows its groups: the project with the most recent chat
/// first, ties in the order of [projects]; projects without chats follow in the order of
/// [projects]. [projectOf] gives the project of a copy, whose chats count as the project's.
List<Project> orderProjectsForSidebar(
  List<Project> projects,
  List<ChatSession> sessions, {
  int Function(int id)? projectOf,
}) {
  final latest = <int, DateTime>{};
  for (final session in sessions) {
    final id = projectOf?.call(session.projectId) ?? session.projectId;
    final known = latest[id];
    if (known == null || session.updatedAt.isAfter(known)) latest[id] = session.updatedAt;
  }
  final withChats = projects.where((p) => latest.containsKey(p.id)).toList()
    ..sort((a, b) {
      final byTime = latest[b.id]!.compareTo(latest[a.id]!);
      return byTime != 0 ? byTime : projects.indexOf(a).compareTo(projects.indexOf(b));
    });
  return <Project>[...withChats, ...projects.where((p) => !latest.containsKey(p.id))];
}

/// [sessions] with the pinned ones first, the one pinned last at the top; the others in their order.
List<ChatSession> pinnedFirst(List<ChatSession> sessions) => <ChatSession>[
  ...sessions.where((chat) => chat.pinnedAt != null).toList()
    ..sort((a, b) => b.pinnedAt!.compareTo(a.pinnedAt!)),
  ...sessions.where((chat) => chat.pinnedAt == null),
];

/// The chats of [sessions] as the sidebar shows them, without those of the [collapsed] projects.
/// The arguments are those of [orderProjectsForSidebar].
List<ChatSession> sidebarChats(
  List<Project> projects,
  List<ChatSession> sessions, {
  required Set<int> collapsed,
  int Function(int id)? projectOf,
}) => <ChatSession>[
  for (final project in orderProjectsForSidebar(projects, sessions, projectOf: projectOf))
    if (!collapsed.contains(project.id))
      for (final session in sessions)
        if ((projectOf?.call(session.projectId) ?? session.projectId) == project.id) session,
];

/// The chat [step] places after the one with the id [current] in [chats], around the ends. From a
/// chat that is not in [chats] it is the first one, or the last one going back; `null` when there
/// is no other chat.
ChatSession? neighbourOf(List<ChatSession> chats, int? current, {required int step}) {
  if (chats.isEmpty) return null;
  final index = chats.indexWhere((chat) => chat.id == current);
  if (index < 0) return step > 0 ? chats.first : chats.last;
  final next = chats[(index + step) % chats.length];
  return next.id == current ? null : next;
}
