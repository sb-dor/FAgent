import 'dart:io';

import 'package:path/path.dart' as p;

/// The built-in rule of a project whose business logic is written with `package:control`.
const String controlRuleName = 'controllers';

/// The built-in rule of a project whose business logic is written with `package:bloc`.
const String blocRuleName = 'bloc';

/// The built-in rules of which a project gets one: the rule of its state management package.
const Set<String> stateManagementRuleNames = <String>{controlRuleName, blocRuleName};

/// The state management rule of the project at [root]: [blocRuleName] when a `pubspec.yaml` of it
/// (the root or a member in `apps/`) depends on `bloc` or `flutter_bloc` and none depends on
/// `control`, [controlRuleName] when one depends on `control` or the project is an app (it has
/// `lib/main.dart` or `apps/`), and `null` for a package or a plugin on neither: it leaves state
/// management to the apps that use it. A file that cannot be read counts as no dependency.
String? stateManagementRuleOf(String root) {
  final pubspecs = <File>[
    File(p.join(root, 'pubspec.yaml')),
    if (Directory(p.join(root, 'apps')).existsSync())
      for (final app in Directory(p.join(root, 'apps')).listSync().whereType<Directory>())
        File(p.join(app.path, 'pubspec.yaml')),
  ];
  var bloc = false;
  for (final pubspec in pubspecs) {
    final String text;
    try {
      if (!pubspec.existsSync()) continue;
      text = pubspec.readAsStringSync();
    } on FileSystemException {
      continue;
    }
    if (_dependsOn(text, 'control')) return controlRuleName;
    bloc = bloc || _dependsOn(text, 'bloc') || _dependsOn(text, 'flutter_bloc');
  }
  if (bloc) return blocRuleName;
  final app =
      File(p.join(root, 'lib', 'main.dart')).existsSync() ||
      Directory(p.join(root, 'apps')).existsSync();
  return app ? controlRuleName : null;
}

/// The sections of the `controllers` rule that have another name in the `bloc` rule and that other
/// rules point to.
const Map<String, String> _blocSections = <String, String>{
  'Multiple controllers in one feature': 'Blocs talk through widgets',
  'Testing a controller': 'Testing a bloc',
  'Mutation features (creation, deletion)': 'One file per bloc',
};

/// A rule or a template file as a project with the state management rule [ruleName] gets it: they
/// are written for [controlRuleName], and a [blocRuleName] project has no
/// `docs/rules/controllers.md`, so their links go to the section of the same meaning in
/// `docs/rules/bloc.md`.
String linkStateManagementRule(String text, String ruleName) {
  if (ruleName != blocRuleName) return text;
  var linked = text;
  for (final MapEntry(key: section, value: blocSection) in _blocSections.entries) {
    // The words of a title may be on two lines, and so may the link.
    linked = linked.replaceAllMapped(
      RegExp(
        '"${RegExp.escape(section).replaceAll(' ', r'\s+')}"(\\s+(?:in|of)\\s+`?docs/rules/controllers\\.md)',
      ),
      (match) => '"$blocSection"${match[1]}',
    );
  }
  return linked.replaceAll('docs/rules/$controlRuleName.md', 'docs/rules/$blocRuleName.md');
}

/// Whether [pubspec] lists [package] as a dependency: a `  <package>:` key indented under a
/// section.
bool _dependsOn(String pubspec, String package) =>
    RegExp('^\\s+${RegExp.escape(package)}:', multiLine: true).hasMatch(pubspec);
