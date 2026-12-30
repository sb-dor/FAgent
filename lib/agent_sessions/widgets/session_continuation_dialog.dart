import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/outlined_input.dart';
import 'package:flutter_code_agent/agent_sessions/controller/agent_sessions_controller.dart';
import 'package:flutter_code_agent/agent_sessions/controller/session_adoption_controller.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:material_ui/material_ui.dart';

/// {@template session_continuation_dialog}
/// Lists the sessions agents keep for a project, also those of a terminal, and makes a chat of the
/// one the user picks.
/// {@endtemplate}
class SessionContinuationDialog extends StatefulWidget {
  /// {@macro session_continuation_dialog}
  const SessionContinuationDialog({required this.projectId, required this.agents, super.key});

  /// Shows the dialog. Completes with the id of the new chat, or `null` without one.
  static Future<int?> show(
    BuildContext context, {
    required int projectId,
    required List<AgentInfo> agents,
  }) => showDialog<int>(
    context: context,
    builder: (context) => SessionContinuationDialog(projectId: projectId, agents: agents),
  );

  /// `projects.id` of the project.
  final int projectId;

  /// The agents to ask.
  final List<AgentInfo> agents;

  @override
  State<SessionContinuationDialog> createState() => _SessionContinuationDialogState();
}

class _SessionContinuationDialogState extends State<SessionContinuationDialog> {
  late final AgentSessionsController _sessions;
  late final SessionAdoptionController _adoption;
  final TextEditingController _filter = TextEditingController();

  @override
  void initState() {
    super.initState();
    final repository = Dependencies.of(context).agentSessionsRepository;
    _sessions = AgentSessionsController(repository: repository)
      ..load(widget.projectId, <String>[for (final agent in widget.agents) agent.id]);
    _adoption = SessionAdoptionController(repository: repository);
  }

  @override
  void dispose() {
    _sessions.dispose();
    _adoption.dispose();
    _filter.dispose();
    super.dispose();
  }

  String _nameOf(String agentId) =>
      widget.agents.where((agent) => agent.id == agentId).firstOrNull?.name ?? agentId;

  @override
  Widget build(BuildContext context) =>
      StateConsumer<SessionAdoptionController, SessionAdoptionState>(
        controller: _adoption,
        listener: (context, controller, previous, current) {
          if (current case SessionAdoption$CompletedState(:final sessionId)) {
            Navigator.pop(context, sessionId);
          }
        },
        builder: (context, adoption, _) {
          final localization = Localization.of(context);
          final colors = context.colors;
          final small = Theme.of(context).textTheme.bodySmall;
          final isOpening = adoption is SessionAdoption$InProgressState;
          return PopScope(
            canPop: !isOpening,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
              title: Text(localization.sessionContinueTitle),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: <Widget>[
                    Text(
                      localization.sessionContinueHint,
                      style: small?.copyWith(color: colors.muted),
                    ),
                    if (adoption case SessionAdoption$ErrorState(:final error))
                      Text(
                        errorText(localization, error),
                        style: small?.copyWith(color: colors.danger),
                      ),
                    Flexible(
                      child: isOpening
                          ? _Progress(localization.sessionOpening)
                          : ListenableBuilder(
                              listenable: Listenable.merge(<Listenable>[_sessions, _filter]),
                              builder: (context, _) => _content(context),
                            ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: isOpening ? null : () => Navigator.pop(context),
                  child: Text(localization.cancel),
                ),
              ],
            ),
          );
        },
      );

  Widget _content(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall;
    switch (_sessions.state) {
      case AgentSessions$InitialState() || AgentSessions$InProgressState():
        return _Progress(localization.sessionAsking);
      case AgentSessions$ErrorState(:final error):
        return Text(errorText(localization, error), style: small?.copyWith(color: colors.danger));
      case AgentSessions$CompletedState(:final list):
        final words = _filter.text.trim().toLowerCase();
        final shown = <ListedSession>[
          for (final listed in list.sessions)
            if (listed.session.title.toLowerCase().contains(words)) listed,
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: <Widget>[
            for (final MapEntry(key: agent, value: error) in list.failures.entries)
              Text(
                localization.sessionAgentFailed(_nameOf(agent), errorText(localization, error)),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: small?.copyWith(color: colors.warn),
              ),
            if (list.sessions.isEmpty)
              Text(localization.sessionNone, style: small)
            else ...<Widget>[
              TextField(
                controller: _filter,
                autofocus: true,
                style: Theme.of(context).textTheme.bodyMedium,
                decoration: outlinedInput(context, hint: localization.sessionFilter),
              ),
              if (shown.isEmpty)
                Text(localization.sessionNoMatch, style: small)
              else
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: shown.length,
                        itemBuilder: (context, index) => _SessionRow(
                          listed: shown[index],
                          agent: _nameOf(shown[index].agentId),
                          onTap: () => _adoption.adopt(widget.projectId, shown[index]),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        );
    }
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: <Widget>[
      Text(text, style: Theme.of(context).textTheme.bodySmall),
      const LinearProgressIndicator(),
    ],
  );
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.listed, required this.agent, required this.onTap});

  final ListedSession listed;
  final String agent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final theme = Theme.of(context).textTheme;
    final material = MaterialLocalizations.of(context);
    final (agentId: _, :session) = listed;
    final time = session.updatedAt?.toLocal();
    final when = time == null
        ? null
        : '${material.formatMediumDate(time)}, ${material.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.medium),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              session.title.isEmpty
                  ? localization.sessionUntitled
                  : session.title.replaceAll(RegExp(r'\s+'), ' '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyMedium,
            ),
            Text(
              <String>[agent, ?when].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.bodySmall?.copyWith(color: context.colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
