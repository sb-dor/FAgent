import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/project_creation/data/liquid_glass_files.dart';
import 'package:flutter_code_agent/project_creation/data/project_template.dart';
import 'package:flutter_code_agent/project_creation/models/new_project_request.dart';
import 'package:flutter_code_agent/project_rules/data/project_rules_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// What `flutter create` of Flutter 3.50 writes.
const String _appDelegate = '''
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
''';

/// The template file at [path] of an app `my_app`.
String _filled(String path, {required bool liquidGlass}) => fillProjectTemplate(
  File('$projectTemplateRoot$path').readAsStringSync(),
  package: 'my_app',
  date: DateTime(2027),
  liquidGlass: liquidGlass,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final glassWord = RegExp('glass|g1455', caseSensitive: false);

  /// Every template file an app can get.
  final templates = <String>{
    ...projectTemplateFiles,
    for (final value in StateManagement.values) ...stateManagementTemplateFiles(value).keys,
    for (final value in CrashReporter.values) ...crashReporterTemplateFiles(value).keys,
  };

  test('a project without glass has no word and no mark of it', () {
    for (final path in templates) {
      expect(_filled(path, liquidGlass: false), isNot(contains(glassWord)), reason: path);
    }
    expect(skeletonPubAddArguments, isNot(contains('g1455')));
  });

  test('a project with glass has its lines and no mark', () {
    final startup = <String>[
      for (final path in templates)
        if (_filled(path, liquidGlass: true).contains(glassWord)) path,
    ];
    expect(
      startup,
      unorderedEquals(<String>[
        'lib/initialization/data/initialization.dart',
        'lib/initialization/data/initialization_bloc.dart',
        'lib/initialization/data/initialize_dependencies.dart',
        'lib/initialization/models/dependencies.dart',
        'lib/initialization/widget/app.dart',
      ]),
    );
    for (final path in startup) {
      expect(_filled(path, liquidGlass: true), isNot(contains('liquid_glass}}')), reason: path);
    }
  });

  test('a mark that is not closed is a mistake in the template', () {
    expect(
      () => fillProjectTemplate(
        'a\n// {{#liquid_glass}}\nb\n',
        package: 'my_app',
        date: DateTime(2027),
      ),
      throwsFormatException,
    );
  });

  test('the newest version of the package is taken', () {
    expect(skeletonPubAddArgumentsFor(uiPath: 'packages/ui', liquidGlass: true), contains('g1455'));
  });

  test('every file is an asset, belongs to the app and leaves no placeholder', () async {
    for (final path in liquidGlassAppFiles) {
      final text = fillProjectTemplate(
        await rootBundle.loadString('$liquidGlassRoot$path'),
        package: 'my_app',
        date: DateTime(2027),
      );
      expect(text, isNot(contains('{{')), reason: path);
      for (final match in RegExp(
        "import '(package:my_app/_core/glass/[^']+|[^':]+)'",
      ).allMatches(text)) {
        final file = match[1]!.startsWith('package:')
            ? match[1]!.replaceFirst('package:my_app/', 'lib/')
            : p.posix.join(p.posix.dirname(path), match[1]);
        expect(liquidGlassAppFiles, contains(file), reason: path);
      }
    }
    final onDisk = <String>[
      for (final folder in <String>['lib', 'test'])
        for (final file in Directory('$liquidGlassRoot$folder').listSync(recursive: true))
          if (file is File) file.path.substring(liquidGlassRoot.length),
    ];
    expect(liquidGlassAppFiles, unorderedEquals(onDisk));
  });

  group('the Swift part', () {
    final swift = File(liquidGlassSwiftAsset).readAsStringSync();

    test('goes into the AppDelegate: its import, its registration, its class', () {
      final text = appDelegateWithGlass(_appDelegate, swift)!;
      expect(text, startsWith('import Flutter\nimport Metal\nimport UIKit\n'));
      expect(
        text,
        contains(
          '    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)\n'
          '    GlassConditions.register(with: engineBridge.applicationRegistrar.messenger())\n',
        ),
      );
      expect(text, endsWith('}\n\n$swift'));
    });

    test('is there once, however often it is put in', () {
      final text = appDelegateWithGlass(_appDelegate, swift)!;
      expect(appDelegateWithGlass(text, swift), text);
    });

    test('has no place in an AppDelegate of another layout', () {
      for (final line in <String>[
        'import UIKit\n',
        '    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)\n',
      ]) {
        expect(appDelegateWithGlass(_appDelegate.replaceFirst(line, ''), swift), isNull);
      }
    });

    test('speaks on the channel Dart listens to', () {
      final name = RegExp(r'FlutterEventChannel\(name: "([^"]+)"').firstMatch(swift)![1];
      final dart = File('${liquidGlassRoot}lib/_core/glass/glass_setting.dart').readAsStringSync();
      expect(dart, contains("EventChannel('$name')"));
      for (final key in <String>['reducesTransparency', 'isWeak']) {
        expect(swift, contains('"$key":'));
        expect(dart, contains("'$key':"));
      }
    });
  });

  group('the rule', () {
    final rule = File(liquidGlassRuleAsset).readAsStringSync();

    test('has nothing of the app it comes from', () {
      for (final trace in <Pattern>[
        RegExp('this app', caseSensitive: false),
        'glass-panels.md',
        'mockup',
        RegExp('audiobook|narrator|chapter', caseSensitive: false),
        RegExp('[А-Яа-я]'),
      ]) {
        expect(rule, isNot(contains(trace)));
      }
    });

    test('names the files the project has, and no others', () {
      final named = <String>{
        for (final match in RegExp(r'`((?:lib|test)/_core/glass/[a-z_]+\.dart)`').allMatches(rule))
          match[1]!,
      };
      expect(named, liquidGlassAppFiles.toSet());
    });

    test('leads to the skill inside the package', () {
      expect(rule, contains('skills/g1455/SKILL.md'));
      expect(rule, contains('.dart_tool/package_config.json'));
    });

    test('has sections for what it refers to', () {
      for (final match in RegExp('(?:See|under) "([^"]+)"').allMatches(rule)) {
        expect(rule, contains('\n## ${match[1]}\n'));
      }
    });
  });

  test(
    'AGENTS.md names the rule in a section of its own, which the built-in rules leave alone',
    () {
      final text = agentsMdWithGlass('# Shop\n');
      expect(text, startsWith('# Shop\n\n$glassSectionStart\n'));
      expect(text, contains('`$liquidGlassRulePath`'));
      expect(agentsMdWithGlass(text), text);
      expect(agentsMdWithRules(text, const []), contains('`$liquidGlassRulePath`'));
    },
  );
}
