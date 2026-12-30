/// Asks the agent to review the changes of its chat; in English, like the other texts the panes hand
/// to the agent.
const String reviewRequest = '''
Review the changes made in this chat. Look for mistakes: wrong behaviour, missed cases, leaks, breaks in code that uses what changed. Read the code around a change before you judge it. Do not change any file.

Leave each finding at its line with the tool comment_on_change: what goes wrong and when, in a sentence or two. Leave out matters of taste and what you have not checked. When the tool cannot take a finding, put it in your answer. End with one line: how many findings there are, or that you found none.''';
