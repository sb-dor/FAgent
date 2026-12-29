/// Asks the agent of a copy to bring the branch [into] of the project in, where [conflicts] are; in
/// English, like the other texts the panes hand to the agent.
String mergeRequest(String into, List<String> conflicts) =>
    '''
Merge `$into` into this branch and resolve the conflicts. Both sides changed these files:
${conflicts.map((path) => '- `$path`').join('\n')}

Keep what both sides meant, check that the project still analyzes and its tests pass, then commit the merge. Do not push.''';
