@Tags(<String>['dart_analysis'])
library;

import 'dart:io' as io;

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:flutter_code_agent/code_view/models/snippet_variables.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Opt-in: `DART_LSP_TEST=1 flutter test --tags dart_analysis test/integration/builtin_snippets_test.dart`.
///
/// Inserts every built-in snippet where it belongs, each into a file of its own in a new Flutter
/// project, and asks the real `dart language-server` for errors and deprecations. A choice gets a
/// file for each of its options. The packages come from the pub cache; nothing is downloaded.
void main() {
  final enabled = io.Platform.environment['DART_LSP_TEST'] == '1';

  test('every built-in snippet compiles without deprecations', () async {
    final environment = ShellEnvironment(Map<String, String>.of(io.Platform.environment));
    final temporary = io.Directory.systemTemp.createTempSync('builtin_snippets_');
    // The server names the resolved path (`/private/var/…` on macOS).
    final root = temporary.resolveSymbolicLinksSync();
    addTearDown(() => temporary.deleteSync(recursive: true));
    final files = _files(p.join(root, 'lib'));
    _write(p.join(root, 'pubspec.yaml'), _pubspec);
    _write(p.join(root, 'lib', 'stub.dart'), '');
    _write(p.join(root, 'lib', 'js.dart'), '');
    _write(p.join(root, 'lib', 'io.dart'), '');
    for (final MapEntry(key: path, value: file) in files.entries) {
      _write(path, file.text);
      for (final MapEntry(key: extension, value: text) in file.generated.entries) {
        _write(p.setExtension(path, extension), text);
      }
    }
    final packages = await io.Process.run(
      'flutter',
      const <String>['pub', 'get', '--offline'],
      workingDirectory: root,
      environment: environment.variables,
    );
    expect(packages.exitCode, 0, reason: '${packages.stdout}\n${packages.stderr}');

    final analysis = DartAnalysisRepositoryImpl(root: root, environment: environment);
    addTearDown(analysis.dispose);
    final diagnostics = <String, List<DartDiagnostic>>{};
    final subscription = analysis.diagnostics.listen(
      (file) => diagnostics[file.path] = file.diagnostics,
    );
    addTearDown(subscription.cancel);
    final analyzed = analysis.analyzed.first;
    for (final MapEntry(key: path, value: file) in files.entries) {
      analysis.open(path, file.text);
    }
    await analyzed.timeout(const Duration(minutes: 2));

    final notAnalyzed = <String>[
      for (final MapEntry(key: path, value: file) in files.entries)
        if (!(diagnostics[path] ?? const <DartDiagnostic>[]).any(file.isControl)) file.snippet,
    ];
    expect(notAnalyzed, isEmpty);
    final problems = <String>[
      for (final MapEntry(key: path, value: file) in files.entries)
        for (final diagnostic in diagnostics[path]!)
          if (_isProblem(diagnostic) &&
              !file.isControl(diagnostic) &&
              !file.isOldImport(diagnostic))
            '${file.snippet}: ${diagnostic.message} (${diagnostic.code})\n${file.inserted}',
    ];
    expect(problems, isEmpty, reason: problems.join('\n\n'));

    // The server does report deprecations: the old import of Material is one.
    final material = files.entries.firstWhere((file) => file.value.snippet == 'fimpmat');
    expect(diagnostics[material.key]!.where(_isDeprecation), hasLength(1));
  }, skip: enabled ? false : 'Runs the real dart language-server; set DART_LSP_TEST=1');
}

/// A file with the text [inserted] by [snippet] and, by extension, the [generated] files it names.
final class _File {
  const _File({
    required this.snippet,
    required this.inserted,
    required this.text,
    required this.generated,
  });

  /// The last line of every file, an error. The server says nothing about a file without problems,
  /// so this one shows that the file was analyzed.
  static const String control = "const int control = '';";

  final String snippet;
  final String inserted;
  final String text;
  final Map<String, String> generated;

  String _lineOf(DartDiagnostic diagnostic) => text.split('\n')[diagnostic.range.start.line];

  /// Whether [diagnostic] is the error of [control]. Its line alone does not tell: a missing `}` is
  /// reported there too.
  bool isControl(DartDiagnostic diagnostic) =>
      diagnostic.code == 'invalid_assignment' && _lineOf(diagnostic) == control;

  /// Whether [diagnostic] is the deprecation of Flutter's own `material.dart` or `cupertino.dart`,
  /// which are right for projects before 3.47.
  bool isOldImport(DartDiagnostic diagnostic) =>
      _isDeprecation(diagnostic) &&
      const <String>{
        "import 'package:flutter/material.dart';",
        "import 'package:flutter/cupertino.dart';",
      }.contains(_lineOf(diagnostic));
}

bool _isDeprecation(DartDiagnostic diagnostic) =>
    diagnostic.code?.startsWith('deprecated_') ?? false;

bool _isProblem(DartDiagnostic diagnostic) =>
    diagnostic.severity == DartSeverity.error || _isDeprecation(diagnostic);

void _write(String path, String text) => io.File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(text);

/// The files to check by path, all in [folder]: one for each snippet with its choices at their
/// first options, and one for each other option.
Map<String, _File> _files(String folder) {
  final snippets = readSnippetFile(io.File('assets/snippets/dart.json').readAsStringSync());
  final names = <String>{for (final snippet in snippets) snippet.prefixes.first};
  expect(_places.keys.toSet(), names, reason: 'every snippet needs its place');

  final files = <String, _File>{};
  for (final (number, template) in snippets.indexed) {
    final name = template.prefixes.first;
    final place = _places[name]!;

    void add(String suffix, String Function(Snippet snippet) textOf) {
      final path = p.join(folder, 'probe_$number$suffix.dart');
      final variables = snippetVariables(path, DateTime(2026, 12, 23));
      final className = Snippet.parse(
        r'${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/}',
        variables: variables,
      ).text;
      final inserted = textOf(Snippet.parse(template.body, variables: variables));
      final base = p.basename(path);
      files[path] = _File(
        snippet: name,
        inserted: inserted,
        text: <String>[
          place.around.replaceAll('NAME', className).replaceFirst('SNIPPET', inserted),
          _File.control,
        ].join('\n'),
        generated: <String, String>{
          for (final MapEntry(key: extension, value: text) in place.generated.entries)
            extension: text.replaceAll('FILE', base),
        },
      );
    }

    add('', (snippet) => snippet.text);
    for (final stop in Snippet.parse(template.body).stops) {
      for (final (index, option) in stop.choices.indexed.skip(1)) {
        add('_${stop.index}_$index', (snippet) {
          final offsets = snippet.stops.firstWhere((other) => other.index == stop.index).offsets;
          return offsets.reversed.fold(
            snippet.text,
            (text, offset) => text.replaceRange(offset.$1, offset.$2, option),
          );
        });
      }
    }
  }
  return files;
}

const String _pubspec = '''
name: builtin_snippets
publish_to: none
environment:
  sdk: ^3.13.0
dependencies:
  cupertino_ui: any
  flutter:
    sdk: flutter
  material_ui: any
  meta: any
dev_dependencies:
  flutter_test:
    sdk: flutter
''';

/// Where a snippet goes: the file [around] it, with `SNIPPET` where it is inserted and `NAME` for
/// the class named after the file; and the [generated] files next to it, by extension.
final class _Place {
  const _Place(this.around, {this.generated = const <String, String>{}});

  /// A whole file or its beginning.
  static const _Place file = _Place('SNIPPET\n');

  /// A declaration, or something before one.
  static const _Place declaration = _Place('$_imports\nSNIPPET\n');
  static const _Place beforeClass = _Place('$_imports\nSNIPPET\nclass NAME {}\n');
  static const _Place beforeFunction = _Place('$_imports\nSNIPPET\nvoid run() {}\n');

  static const _Place statement = _Place('$_imports\n$_names\nvoid run() {\n  SNIPPET\n}\n');

  /// An expression that is a widget, and one that is not.
  static const _Place widget = _Place(
    '$_imports\n$_names\nclass NAME extends StatelessWidget {\n  const NAME({super.key});\n\n'
    '  @override\n  Widget build(BuildContext context) {\n    return SNIPPET;\n  }\n}\n',
  );
  static const _Place value = _Place('$_imports\nfinal value = SNIPPET;\n');

  /// Members of a class, by what the class extends.
  static const _Place member = _Place(
    '$_imports\nclass NAME {\n  NAME.of(this.id, this.name);\n\n'
    '  final int id;\n  final String name;\n\n  SNIPPET\n}\n',
  );
  static const _Place constructor = _Place(
    '$_imports\nclass NAME {\n  SNIPPET\n\n  final String name;\n}\n',
  );
  static const _Place getter = _Place(
    '$_imports\nclass NAME {\n  final dynamic _name = 1;\n\n  SNIPPET\n}\n',
  );
  static const _Place ofStatelessWidget = _Place(
    '$_imports\nclass NAME extends StatelessWidget {\n  const NAME({super.key});\n\n'
    '  SNIPPET\n}\n',
  );
  static const _Place ofBuiltWidget = _Place(
    '$_imports\nclass NAME extends StatelessWidget {\n  const NAME({super.key});\n\n'
    "  final String title = '';\n\n  SNIPPET\n\n"
    '  @override\n  Widget build(BuildContext context) => const Placeholder();\n}\n',
  );
  static const _Place ofInheritedWidget = _Place(
    '$_imports\nclass NAME extends InheritedWidget {\n'
    '  const NAME({required super.child, super.key});\n\n  SNIPPET\n\n'
    '  @override\n  bool updateShouldNotify(NAME oldWidget) => false;\n}\n',
  );
  static const _Place ofStatefulWidget = _Place(
    '$_imports\nclass NAME extends StatefulWidget {\n  const NAME({super.key});\n\n  SNIPPET\n\n'
    '  @override\n  State<NAME> createState() => NAMEState();\n}\n\n'
    'class NAMEState extends State<NAME> {\n'
    '  @override\n  Widget build(BuildContext context) => const Placeholder();\n}\n',
  );
  static const _Place ofState = _Place(
    '$_imports\nclass NAME extends StatefulWidget {\n  const NAME({super.key});\n\n'
    '  @override\n  State<NAME> createState() => _NAMEState();\n}\n\n'
    'class _NAMEState extends State<NAME> {\n  SNIPPET\n\n'
    '  @override\n  Widget build(BuildContext context) => const Placeholder();\n}\n',
  );

  final String around;
  final Map<String, String> generated;

  static const String _imports = '''
import 'dart:developer' show log;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
''';

  /// The names of the user's own code that the snippets start with.
  static const String _names = '''
late Animation<double> animation;
late ScrollController controller;
late Future<Object> future;
late bool isVisible;
late List<Object> list;
late Listenable listenable;
late Stream<Object> stream;
late ValueListenable<int> valueListenable;
''';
}

/// The place of every snippet, by its first short name.
const Map<String, _Place> _places = <String, _Place>{
  // Apps and classes.
  'mateapp': _Place.file,
  'cupeapp': _Place.file,
  'stl': _Place.declaration,
  'stlChild': _Place.declaration,
  'stf': _Place.declaration,
  'stfChild': _Place.declaration,
  'inh': _Place.declaration,
  'painter': _Place.declaration,
  'clipper': _Place.declaration,
  'dcla': _Place.declaration,
  'dclae': _Place.declaration,
  // Members of a widget and its State.
  'build': _Place.ofStatelessWidget,
  'initS': _Place.ofState,
  'didChangeD': _Place.ofState,
  'didUpdateW': _Place.ofState,
  'reassemble': _Place.ofState,
  'dispose': _Place.ofState,
  'debugFillProperties': _Place.ofBuiltWidget,
  'of': _Place.ofInheritedWidget,
  'stateOf': _Place.ofStatefulWidget,
  'widgetOf': _Place.ofBuiltWidget,
  // Widgets, builders, scrolling and layout.
  'scaffold': _Place.widget,
  'ftxt': _Place.widget,
  'fic': _Place.widget,
  'felbtn': _Place.widget,
  'switcher': _Place.widget,
  'repBound': _Place.widget,
  'builder': _Place.widget,
  'stfBuilder': _Place.widget,
  'strBuilder': _Place.widget,
  'futBuilder': _Place.widget,
  'animBuilder': _Place.widget,
  'lisBuilder': _Place.widget,
  'valLisBuilder': _Place.widget,
  'tweenAnimBuilder': _Place.widget,
  'orientBuilder': _Place.widget,
  'layBuilder': _Place.widget,
  'listViewBuilder': _Place.widget,
  'listViewSeparated': _Place.widget,
  'gridViewBuilder': _Place.widget,
  'gridViewCount': _Place.widget,
  'gridViewE': _Place.widget,
  'customScrollV': _Place.widget,
  'singleChildSV': _Place.widget,
  'row': _Place.widget,
  'col': _Place.widget,
  'wrap': _Place.widget,
  'stack': _Place.widget,
  'fittedbox': _Place.widget,
  'fcont': _Place.widget,
  'fcent': _Place.widget,
  'fex': _Place.widget,
  'fszb': _Place.widget,
  'fszbw': _Place.widget,
  'fszbh': _Place.widget,
  'fedgall': _Place.value,
  'fedgonly': _Place.value,
  'fedgsym': _Place.value,
  'fedgsymv': _Place.value,
  'fedgsymh': _Place.value,
  // Language.
  'dinvar': _Place.member,
  'dprinvar': _Place.member,
  'dvar': _Place.statement,
  'dfinal': _Place.statement,
  'dconst': _Place.statement,
  'dlist': _Place.member,
  'dmap': _Place.member,
  'dset': _Place.member,
  'dgetarr': _Place.getter,
  'dmt': _Place.member,
  'dprmt': _Place.member,
  'darr': _Place.member,
  'dprarr': _Place.member,
  'dan': _Place.value,
  'dopnctor': _Place.constructor,
  'toStr': _Place.member,
  'hashCode': _Place.member,
  'nosm': _Place.member,
  'reverseList': _Place.statement,
  'stopwatch': _Place.statement,
  'testWidget': _Place.statement,
  'pragma': _Place.beforeFunction,
  'deprecated': _Place.beforeClass,
  'meta': _Place.beforeClass,
  'coverage': _Place.beforeClass,
  'dvd': _Place.beforeClass,
  // Imports, exports and parts.
  'fimpmat': _Place.file,
  'dimpmeta': _Place.file,
  'dconvert': _Place.file,
  'dimpas': _Place.file,
  'dimpshow': _Place.file,
  'dimphide': _Place.file,
  'dimplazy': _Place.file,
  'dexshow': _Place.file,
  'dexhide': _Place.file,
  'conditional': _Place.file,
  'part': _Place('SNIPPET\n', generated: <String, String>{'.g.dart': "part of 'FILE';\n"}),
  'mocks': _Place('SNIPPET\n', generated: <String, String>{'.mocks.dart': ''}),
  // Documentation comments.
  'newtmpl': _Place.beforeClass,
  'usetmpl': _Place.beforeClass,
  'doc-category': _Place.beforeClass,
  'doc-image': _Place.beforeClass,
  'doc-animation': _Place.beforeClass,
  'doc-html': _Place.beforeClass,
};
