import 'package:flutter_code_agent/project_creation/models/project_team.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const needed = <TeamRole>{TeamRole.developer, TeamRole.codeReviewer, TeamRole.tester};

  test('nothing is chosen at first', () {
    const choice = TeamChoice();
    expect(choice.team, isFalse);
    expect(choice.board, isFalse);
    expect(choice.roles, isEmpty);
  });

  test('the team comes with the roles one person needs, and goes as a whole', () {
    final on = const TeamChoice().toggleTeam();
    expect(on.team, isTrue);
    expect(on.roles, needed);
    expect(on.toggleTeam().roles, isEmpty);
  });

  test('without the board the product owner and the designer cannot be chosen', () {
    final choice = const TeamChoice().toggleTeam();
    for (final role in TeamRole.values) {
      expect(choice.isAvailable(role), needed.contains(role), reason: role.name);
    }
    expect(choice.toggleRole(TeamRole.productOwner).roles, needed);
    expect(choice.toggleRole(TeamRole.designer).roles, needed);
  });

  test('a role is taken off and put back; without the last one there is no team', () {
    var choice = const TeamChoice().toggleTeam().toggleRole(TeamRole.tester);
    expect(choice.roles, <TeamRole>{TeamRole.developer, TeamRole.codeReviewer});
    expect(choice.toggleRole(TeamRole.tester).roles, needed);
    choice = choice.toggleRole(TeamRole.developer).toggleRole(TeamRole.codeReviewer);
    expect(choice.team, isFalse);
    expect(choice.toggleTeam().roles, needed);
  });

  test('the board brings the whole team', () {
    final choice = const TeamChoice().toggleBoard();
    expect(choice.board, isTrue);
    expect(choice.team, isTrue);
    expect(choice.roles, TeamRole.values.toSet());
    expect(TeamRole.values.every(choice.isAvailable), isTrue);
  });

  test('with the board the team and the product owner stay, the other roles can go', () {
    var choice = const TeamChoice().toggleBoard().toggleTeam();
    expect(choice.roles, TeamRole.values.toSet());
    for (final role in TeamRole.values) {
      expect(choice.isLocked(role), role == TeamRole.productOwner, reason: role.name);
      choice = choice.toggleRole(role);
    }
    expect(choice.roles, <TeamRole>{TeamRole.productOwner});
    expect(choice.team, isTrue);
  });

  test('turning the board off brings back the choice there was', () {
    final before = const TeamChoice().toggleTeam().toggleRole(TeamRole.tester);
    final after = before.toggleBoard().toggleRole(TeamRole.developer).toggleBoard();
    expect(after.board, isFalse);
    expect(after.roles, before.roles);
    expect(const TeamChoice().toggleBoard().toggleBoard().team, isFalse);
    expect(after.toggleBoard().roles, TeamRole.values.toSet());
  });
}
