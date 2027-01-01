import 'package:flutter/foundation.dart';

/// A role of the team of agents a new project can get: a subagent of Claude Code in
/// `.claude/agents/<fileName>.md`.
enum TeamRole {
  /// Writes the requirements and keeps the board.
  productOwner('product-owner', needsBoard: true),

  /// Draws the screens before the code.
  designer('designer', needsBoard: true),

  /// Writes the code and its tests.
  developer('developer'),

  /// Reads code somebody else wrote.
  codeReviewer('code-reviewer'),

  /// Tries to break the finished task in the app.
  tester('tester');

  const TeamRole(this.fileName, {this.needsBoard = false});

  /// The name of the agent and of its file, without `.md`.
  final String fileName;

  /// Whether the role is offered only with the Notion board: one person who builds something with
  /// agents in the chat does not need it.
  final bool needsBoard;
}

/// What the New project form has chosen about the team and the board, and the rules between them.
@immutable
final class TeamChoice {
  /// Nothing chosen, unless told otherwise.
  const TeamChoice() : this._(const <TeamRole>{}, const <TeamRole>{}, board: false);

  const TeamChoice._(this._without, this._with, {required this.board});

  /// The roles chosen while the board is off; kept while it is on.
  final Set<TeamRole> _without;

  /// The roles chosen while the board is on.
  final Set<TeamRole> _with;

  /// Whether the project gets the description of a Notion board, and its team works there.
  final bool board;

  /// The chosen roles.
  Set<TeamRole> get roles => board ? _with : _without;

  /// Whether the project gets a team at all.
  bool get team => roles.isNotEmpty;

  /// Whether [role] can be chosen: some need the board.
  bool isAvailable(TeamRole role) => board || !role.needsBoard;

  /// Whether [role] cannot be taken off: with a board somebody has to keep it.
  bool isLocked(TeamRole role) => board && role == TeamRole.productOwner;

  /// The team on, with every role that needs no board, or off. With the board it stays on.
  TeamChoice toggleTeam() => board
      ? this
      : TeamChoice._(
          team
              ? const <TeamRole>{}
              : <TeamRole>{
                  for (final role in TeamRole.values)
                    if (!role.needsBoard) role,
                },
          _with,
          board: false,
        );

  /// The board on, with the whole team, or off, with the choice there was without it.
  TeamChoice toggleBoard() => TeamChoice._(_without, TeamRole.values.toSet(), board: !board);

  /// [role] taken off or put back, when that is possible.
  TeamChoice toggleRole(TeamRole role) {
    if (!isAvailable(role) || isLocked(role)) return this;
    final changed = roles.contains(role) ? roles.difference({role}) : {...roles, role};
    return board
        ? TeamChoice._(_without, changed, board: true)
        : TeamChoice._(changed, _with, board: false);
  }
}
