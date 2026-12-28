/// Asks the agent to commit [paths]; in English, like the other texts the panes hand to the agent.
String commitRequest(List<String> paths) =>
    '''
Commit these files. Write a message that says what changed and why, in the style of the latest commits:
${paths.map((path) => '- `$path`').join('\n')}

Leave all other changed files alone, and do not push.''';
