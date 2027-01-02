import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository_impl.dart';
import 'package:flutter_code_agent/project_creation/data/project_template.dart';
import 'package:flutter_code_agent/project_creation/models/creation_step.dart';
import 'package:flutter_code_agent/project_creation/models/new_member_request.dart';
import 'package:flutter_code_agent/project_creation/models/new_project_request.dart';
import 'package:flutter_code_agent/project_creation/models/project_team.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/scripted_daemon_process.dart';

const String _flutter = '/sdk/bin/flutter';

/// A `pubspec.yaml` as `flutter create` writes it, cut down.
const String _createdPubspec = '''
name: avera_booking
description: "A new Flutter project."

environment:
  sdk: ^3.10.4

dependencies:
  flutter:
    sdk: flutter

# The following section is specific to Flutter packages.
flutter:

  # The following line ensures that the Material Icons font is
  # included with your application.
  uses-material-design: true
''';

/// The macOS entitlements as `flutter create` writes them: [_debugEntitlements] for Debug and
/// Profile, [_releaseEntitlements] for Release. Sandboxed, with no outgoing connections.
const String _debugEntitlements = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.app-sandbox</key>
	<true/>
	<key>com.apple.security.cs.allow-jit</key>
	<true/>
	<key>com.apple.security.network.server</key>
	<true/>
</dict>
</plist>
''';

const String _releaseEntitlements = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.app-sandbox</key>
	<true/>
</dict>
</plist>
''';

/// An `Info.plist` of iOS or macOS, cut down.
const String _infoPlist = r'''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>$(PRODUCT_NAME)</string>
</dict>
</plist>
''';

/// The `AndroidManifest.xml` of the app, cut down.
const String _androidManifest = r'''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="app"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity android:name=".MainActivity" android:exported="true">
        </activity>
    </application>
</manifest>
''';

/// The platform files `flutter create` writes into [app] for [platforms]: the macOS entitlements
/// and `Info.plist`, the iOS `Info.plist`, the Android manifest.
/// What `flutter create` writes, without the methods nobody edits.
const String _appDelegate = '''
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
''';

void _writePlatformFiles(String app, Iterable<String> platforms) {
  void write(String relative, String text) {
    final file = File(p.joinAll(<String>[app, ...relative.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  if (platforms.contains('macos')) {
    write('macos/Runner/DebugProfile.entitlements', _debugEntitlements);
    write('macos/Runner/Release.entitlements', _releaseEntitlements);
    write('macos/Runner/Info.plist', _infoPlist);
  }
  if (platforms.contains('ios')) {
    write('ios/Runner/Info.plist', _infoPlist);
    write('ios/Runner/AppDelegate.swift', _appDelegate);
  }
  if (platforms.contains('android')) {
    write('android/app/src/main/AndroidManifest.xml', _androidManifest);
  }
}

/// The macOS entitlement that lets the app open outgoing connections (Sentry, Crashlytics).
const String _networkClient = '<key>com.apple.security.network.client</key>\n\t<true/>';

/// The `Info.plist` key that keeps Crashlytics from collecting before the app turns it on.
const String _crashlyticsPlistOff = '<key>FirebaseCrashlyticsCollectionEnabled</key>\n\t<false/>';

/// Files build_runner and gen-l10n write in an app.
const List<String> generated = <String>[
  'lib/home/controller/home_controller.freezed.dart',
  'lib/home/models/order.g.dart',
  'lib/_core/constant/pubspec.yaml.g.dart',
  'lib/_core/assets/assets.gen.dart',
  'lib/_core/router/router.gr.dart',
  'lib/initialization/injection.config.dart',
  'test/home/home_controller_test.mocks.dart',
  'lib/_core/localization/generated/generated_localization.dart',
];

/// Files of an app with similar names that people write.
const List<String> kept = <String>[
  'lib/home/controller/home_controller.dart',
  'lib/_core/constant/config.dart',
  'lib/_core/localization/intl_en.arb',
  'lib/_core/localization/localization.dart',
];

/// Those of [paths] in the project at [root] that git ignores, asked from git itself.
List<String> ignoredByGit(String root, List<String> paths) {
  final init = Process.runSync('git', const <String>['init', '-q'], workingDirectory: root);
  expect(init.exitCode, 0, reason: '${init.stderr}');
  final result = Process.runSync('git', <String>[
    'check-ignore',
    '--no-index',
    ...paths,
  ], workingDirectory: root);
  // 1: none of them is ignored.
  expect(result.exitCode, anyOf(0, 1), reason: '${result.stderr}');
  return const LineSplitter().convert(result.stdout as String);
}

void main() {
  late Directory root;
  late Directory parent;
  late String bin;
  late AppDatabase database;

  /// What the `flutter` function returns.
  late String? flutterPath;

  /// The rule names `writeRules` writes; it creates `docs/rules` when there is any.
  late List<String> ruleNames;

  /// Every project path `writeRules` was called with.
  late List<String> rulesWritten;

  /// The rules each `writeRules` call was told to leave out.
  late List<Set<String>> rulesLeftOut;

  Future<List<String>> writeRules(String projectPath, {Set<String> without = const {}}) async {
    rulesWritten.add(projectPath);
    rulesLeftOut.add(without);
    if (ruleNames.isNotEmpty) {
      Directory(p.join(projectPath, 'docs', 'rules')).createSync(recursive: true);
    }
    return ruleNames;
  }

  late List<ScriptedDaemonProcess> started;
  late ShellEnvironment environment;

  /// How a started process behaves; by default [_finish].
  late void Function(ScriptedDaemonProcess process) script;

  bool isCreate(ScriptedDaemonProcess process) =>
      process.executable == _flutter && process.arguments.first == 'create';

  /// [next], with `flutter create` also writing the platform files of its `--platforms`.
  void Function(ScriptedDaemonProcess process) withPlatformFiles(
    void Function(ScriptedDaemonProcess process) next,
  ) => (process) {
    next(process);
    if (!isCreate(process)) return;
    final platforms = process.arguments.indexOf('--platforms');
    if (platforms < 0) return;
    _writePlatformFiles(process.arguments.last, process.arguments[platforms + 1].split(','));
  };

  /// Plays `flutter create` writing its `pubspec.yaml`, then prints a line and exits with 0.
  void finish(ScriptedDaemonProcess process) {
    if (isCreate(process)) {
      Directory(process.arguments.last).createSync(recursive: true);
      File(p.join(process.arguments.last, 'pubspec.yaml')).writeAsStringSync(_createdPubspec);
    }
    Timer.run(() {
      process
        ..emitLine('ran ${process.arguments.join(' ')}')
        ..exit(0);
    });
  }

  /// What the `dartVersion` function returns.
  late String? dartVersion;

  /// What the `flutterVersion` function returns.
  late String? flutterVersion;

  ProjectCreationRepositoryImpl build({String? home}) {
    final inner = scriptedStarter(ScriptedDaemonProcess.new, started: started);
    return ProjectCreationRepositoryImpl(
      database: database,
      flutter: () async => flutterPath,
      environment: environment,
      writeRules: writeRules,
      loadAsset: (key) => File(key).readAsString(),
      now: () => DateTime(2026, 11, 6),
      dartVersion: () async => dartVersion,
      flutterVersion: () async => flutterVersion,
      startProcess: (executable, arguments, {workingDirectory, environment}) async {
        final process = await inner(
          executable,
          arguments,
          workingDirectory: workingDirectory,
          environment: environment,
        ) as ScriptedDaemonProcess;
        script(process);
        return process;
      },
      home: home ?? p.join(root.path, 'home'),
    );
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('project_creation_impl_test');
    parent = Directory(p.join(root.path, 'projects'))..createSync();
    bin = p.join(root.path, 'bin');
    Directory(bin).createSync();
    File(p.join(bin, 'git')).writeAsStringSync('');
    environment = ShellEnvironment(<String, String>{'PATH': bin, 'HOME': root.path});
    database = AppDatabase(NativeDatabase.memory());
    flutterPath = _flutter;
    dartVersion = '3.14.0';
    flutterVersion = '3.50.0';
    ruleNames = <String>['a'];
    rulesWritten = <String>[];
    rulesLeftOut = <Set<String>>[];
    started = <ScriptedDaemonProcess>[];
    script = finish;
  });

  tearDown(() async {
    await database.close();
    root.deleteSync(recursive: true);
  });

  NewProjectRequest request({
    FlutterProjectType type = FlutterProjectType.app,
    NewProjectTemplate template = NewProjectTemplate.architecture,
    bool gitInit = true,
    Set<FlutterPlatform> platforms = const <FlutterPlatform>{
      FlutterPlatform.macos,
      FlutterPlatform.ios,
      FlutterPlatform.android,
    },
    CrashReporter crashReporter = CrashReporter.sentry,
    StateManagement stateManagement = StateManagement.control,
    Set<TeamRole> team = const <TeamRole>{},
    bool notionBoard = false,
    bool liquidGlass = false,
  }) => NewProjectRequest(
    name: 'avera_booking',
    org: 'com.example',
    parent: parent.path,
    platforms: platforms,
    type: type,
    template: template,
    gitInit: gitInit,
    crashReporter: crashReporter,
    stateManagement: stateManagement,
    team: team,
    notionBoard: notionBoard,
    liquidGlass: liquidGlass,
  );

  NewProjectRequest monorepo({
    NewProjectTemplate template = NewProjectTemplate.architecture,
    bool gitInit = false,
    Set<TeamRole> team = const <TeamRole>{},
    bool liquidGlass = false,
  }) => NewProjectRequest(
    name: 'shop',
    org: 'com.example',
    parent: parent.path,
    template: template,
    gitInit: gitInit,
    structure: ProjectStructure.monorepo,
    team: team,
    liquidGlass: liquidGlass,
  );

  String path() => p.join(parent.path, 'avera_booking');
  String git() => p.join(bin, 'git');

  CreationStep step(CreationRun run, CreationStepKind kind) =>
      run.steps.singleWhere((step) => step.kind == kind);

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(condition(), isTrue, reason: 'timed out');
  }

  group('create', () {
    test("architecture with git runs the five steps' commands", () async {
      final runs = await build().create(request()).toList();

      expect(
        started.map(
          (process) => <Object?>[process.executable, process.arguments, process.workingDirectory],
        ),
        <List<Object?>>[
          <Object?>[
            _flutter,
            <String>[
              'create',
              '--template',
              'app',
              '--org',
              'com.example',
              '--project-name',
              'avera_booking',
              '--platforms',
              'ios,android,macos',
              '--no-pub',
              path(),
            ],
            parent.path,
          ],
          <Object?>[
            git(),
            <String>['init'],
            path(),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', ...skeletonPubAddArguments],
            path(),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', 'material_ui'],
            p.join(path(), 'packages', 'ui'),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.logOnly)],
            p.join(path(), 'packages', 'analytics'),
          ],
          for (final name in sharedPackages)
            <Object?>[
              _flutter,
              <String>['pub', 'add', ...sharedPackagePubAddArguments(name)],
              p.join(path(), 'packages', name),
            ],
          <Object?>[
            _flutter,
            <String>['pub', 'get'],
            path(),
          ],
          <Object?>[
            p.join(p.dirname(_flutter), 'dart'),
            <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
            path(),
          ],
          <Object?>[
            p.join(p.dirname(_flutter), 'dart'),
            <String>['fix', '--apply', '--code=directives_ordering'],
            path(),
          ],
          <Object?>[
            p.join(p.dirname(_flutter), 'dart'),
            <String>['format', '.'],
            path(),
          ],
          <Object?>[
            _flutter,
            <String>['analyze'],
            path(),
          ],
          <Object?>[
            git(),
            <String>['add', '-A'],
            path(),
          ],
          <Object?>[
            git(),
            <String>['commit', '-m', 'Initial commit'],
            path(),
          ],
        ],
      );
      expect(started.map((process) => process.environment), everyElement(environment.variables));
      expect(runs.first.steps.map((step) => step.status), everyElement(CreationStepStatus.pending));
      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.flutterCreate,
        CreationStepKind.gitInit,
        CreationStepKind.skeleton,
        CreationStepKind.analyze,
        CreationStepKind.rules,
        CreationStepKind.firstCommit,
      ]);
      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(runs.last.steps.map((step) => step.took), everyElement(isNotNull));
      expect(step(runs.last, CreationStepKind.analyze).output, <String>['ran analyze']);
      for (final run in runs) {
        expect(
          run.steps.where((step) => step.status == CreationStepStatus.running).length,
          lessThan(2),
        );
      }
    });

    test('plain without git runs create and analyze only', () async {
      final runs = await build()
          .create(request(template: NewProjectTemplate.plain, gitInit: false))
          .toList();

      expect(started.map((process) => process.arguments.first), <String>['create', 'analyze']);
      expect(started.first.arguments, isNot(contains('--no-pub')));
      expect(started.map((process) => process.executable), everyElement(_flutter));
      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.flutterCreate,
        CreationStepKind.analyze,
        CreationStepKind.rules,
      ]);
      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
    });

    test('a package is created with its template, no platforms and no skeleton', () async {
      final runs = await build()
          .create(request(type: FlutterProjectType.package, gitInit: false))
          .toList();

      expect(started.first.arguments, <String>[
        'create',
        '--template',
        'package',
        '--org',
        'com.example',
        '--project-name',
        'avera_booking',
        path(),
      ]);
      expect(started.map((process) => process.arguments.first), <String>['create', 'analyze']);
      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.flutterCreate,
        CreationStepKind.analyze,
        CreationStepKind.rules,
      ]);
    });

    test('a plugin gets its platforms; an FFI package and a module get none', () async {
      await build().create(request(type: FlutterProjectType.plugin, gitInit: false)).toList();
      expect(started.first.arguments, containsAllInOrder(<String>['--template', 'plugin']));
      expect(
        started.first.arguments,
        containsAllInOrder(<String>['--platforms', 'ios,android,macos']),
      );
      expect(started.first.arguments, isNot(contains('--no-pub')));

      for (final (type, template) in const <(FlutterProjectType, String)>[
        (FlutterProjectType.packageFfi, 'package_ffi'),
        (FlutterProjectType.module, 'module'),
      ]) {
        started.clear();
        Directory(path()).deleteSync(recursive: true);
        await build().create(request(type: type, gitInit: false)).toList();
        expect(started.first.arguments, containsAllInOrder(<String>['--template', template]));
        expect(started.first.arguments, isNot(contains('--platforms')), reason: template);
      }
    });

    test('skeleton writes every template file filled', () async {
      final runs = await build().create(request(gitInit: false)).toList();

      for (final relative in projectTemplateFiles) {
        final file = File(p.join(path(), relative));
        expect(file.existsSync(), isTrue, reason: relative);
        expect(file.readAsStringSync(), isNot(contains('{{package}}')), reason: relative);
      }
      expect(
        File(p.join(path(), 'lib', 'main.dart')).readAsStringSync(),
        contains("import 'package:avera_booking/"),
      );
      expect(File(p.join(path(), 'l10n.yaml')).existsSync(), isTrue);
      expect(File(p.join(path(), 'Makefile')).existsSync(), isTrue);
      expect(
        File(p.join(path(), 'CHANGELOG.md')).readAsStringSync(),
        contains('## [1.0.0] - 2026-11-06'),
      );
      expect(
        File(p.join(path(), 'lib', '_core', 'localization', 'intl_en.arb')).existsSync(),
        isTrue,
      );
      final output = step(runs.last, CreationStepKind.skeleton).output;
      expect(output, contains('✎ lib/main.dart'));
      expect(
        output.where((line) => line.startsWith('✎ ')),
        hasLength(
          projectTemplateFiles.length +
              crashReporterTemplateFiles(CrashReporter.sentry).length +
              stateManagementTemplateFiles(StateManagement.control).length +
              sharedPackageTemplateFiles.length +
              telemetryModuleFiles.length +
              telemetryModuleTestFiles.length +
              analyticsPackageFiles(AnalyticsService.logOnly).length,
        ),
      );
    });

    test('a one-app project gets packages/analytics as a workspace member', () async {
      final runs = await build()
          .create(request(gitInit: false).copyWith(analytics: AnalyticsService.firebase))
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      for (final MapEntry(key: from, value: to) in analyticsPackageFiles(
        AnalyticsService.firebase,
      ).entries) {
        expect(
          File(p.join(path(), to)).readAsStringSync(),
          File('$projectTemplateRoot$from').readAsStringSync(),
          reason: to,
        );
      }
      expect(
        File(p.join(path(), 'pubspec.yaml')).readAsStringSync(),
        contains('workspace:\n  - packages/ui\n  - packages/analytics\n'),
      );
      expect(File(p.join(path(), analyticsConfigPath)).existsSync(), isFalse);
      final commands = started.map(
        (process) => <Object?>[process.arguments, process.workingDirectory],
      );
      expect(
        commands,
        anyElement(
          equals(<Object?>[
            <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.firebase)],
            p.join(path(), 'packages', 'analytics'),
          ]),
        ),
      );
      expect(skeletonPubAddArguments, contains('analytics@{path: packages/analytics}'));
      // Firebase Analytics needs `flutterfire configure`, as Crashlytics does.
      expect(runs.last.notes, <CreationNote>[CreationNote.flutterfireConfigure]);
    });

    test(
      'a one-app project gets telemetry, database and api_client as workspace members',
      () async {
        final runs = await build().create(request(gitInit: false)).toList();
        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
        String read(String relative) => File(p.join(path(), relative)).readAsStringSync();
        bool exists(String relative) =>
            FileSystemEntity.typeSync(p.join(path(), relative)) != FileSystemEntityType.notFound;
        expect(
          read('pubspec.yaml'),
          contains(
            'workspace:\n  - packages/ui\n  - packages/analytics\n  - packages/telemetry\n'
            '  - packages/database\n  - packages/api_client\n',
          ),
        );
        for (final name in sharedPackages) {
          // The root's constraint (the fake `flutter create` writes ^3.10.4), once each.
          final pubspec = read('packages/$name/pubspec.yaml');
          expect(pubspec, contains('environment:\n  sdk: ^3.10.4\n'), reason: name);
          expect('resolution: workspace'.allMatches(pubspec), hasLength(1), reason: name);
        }
        expect(exists('lib/_core/api_client'), isFalse);
        expect(exists('lib/_core/database'), isFalse);
        expect(exists('lib/_core/telemetry/error_hub.dart'), isFalse);
        expect(exists('lib/_core/telemetry/app_zone.dart'), isTrue);
        expect(exists('test/_core/telemetry/error_hub_test.dart'), isFalse);
        expect(exists('packages/telemetry/lib/src/error_hub.dart'), isTrue);
        expect(exists('packages/telemetry/test/error_hub_test.dart'), isTrue);
        expect(exists(crashReporterConfigPath), isFalse);
        expect(read('lib/main.dart'), isNot(contains('package:avera_booking/_core/database')));
        expect(
          read('lib/initialization/data/initialize_dependencies.dart'),
          isNot(contains('package:avera_booking/_core/telemetry/error_hub.dart')),
        );
      },
    );

    test('a log-only one app gets no Sentry in the app or in packages/telemetry', () async {
      final runs = await build()
          .create(request(gitInit: false, crashReporter: CrashReporter.logOnly))
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      List<String> pubAddIn(String directory) => started
          .singleWhere(
            (process) =>
                process.arguments.take(2).join(' ') == 'pub add' &&
                process.workingDirectory == directory,
          )
          .arguments;
      expect(pubAddIn(path()), isNot(contains('sentry')));
      expect(pubAddIn(p.join(path(), 'packages', 'telemetry')), isNot(contains('sentry')));
      expect(
        File(p.join(path(), 'packages/telemetry/lib/src/sentry_gateway.dart')).existsSync(),
        isFalse,
      );
    });

    test('a Crashlytics one app keeps its gateway and imports the module by package', () async {
      final runs = await build()
          .create(request(gitInit: false, crashReporter: CrashReporter.crashlytics))
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(
        File(p.join(path(), 'lib/_core/telemetry/crashlytics_gateway.dart')).existsSync(),
        isTrue,
      );
      final reporter = File(p.join(path(), 'lib/_core/telemetry/crash_reporter.dart'))
          .readAsStringSync();
      expect(reporter, contains("import 'package:telemetry/telemetry.dart';"));
      for (final file in telemetryModuleFiles) {
        expect(
          reporter,
          isNot(contains('package:avera_booking/_core/telemetry/$file')),
          reason: file,
        );
      }
    });

    test('the startup of a new project starts the analytics reporter', () async {
      await build().create(request(gitInit: false)).toList();

      expect(
        File(p.join(path(), 'lib/_core/telemetry/expected_failure.dart')).readAsStringSync(),
        contains(
          "<String>{'avera_booking', 'ui', 'analytics', 'telemetry', 'database', 'api_client'}",
        ),
      );
    });

    test('a bloc skeleton gets the bloc observer, startup and build.yaml', () async {
      await build().create(request(gitInit: false, stateManagement: StateManagement.bloc)).toList();

      String read(String relative) => File(p.join(path(), relative)).readAsStringSync();
      expect(
        read('lib/_core/telemetry/bloc_observer.dart'),
        contains('final class AppBlocObserver'),
      );
      expect(
        File(p.join(path(), 'lib/_core/telemetry/controller_observer.dart')).existsSync(),
        isFalse,
      );
      expect(
        read('lib/initialization/data/initialization.dart'),
        allOf(
          contains('Bloc.observer = const AppBlocObserver();'),
          contains("import 'package:avera_booking/_core/telemetry/bloc_observer.dart';"),
        ),
      );
      expect(
        File(p.join(path(), 'lib/initialization/data/initialization_bloc.dart')).existsSync(),
        isFalse,
      );
      expect(read('build.yaml'), contains('lib/**/bloc/*.dart'));
    });

    group('platform files', () {
      String read(String relative) =>
          File(p.joinAll(<String>[path(), ...relative.split('/')])).readAsStringSync();

      setUp(() => script = withPlatformFiles(finish));

      test('a macOS app may open outgoing connections, so its reports can leave', () async {
        await build().create(request(gitInit: false)).toList();

        for (final name in <String>['DebugProfile', 'Release']) {
          final entitlements = read('macos/Runner/$name.entitlements');
          expect(entitlements, contains(_networkClient), reason: name);
          expect(_networkClient.allMatches(entitlements), hasLength(1), reason: name);
          expect(entitlements, endsWith('\t<true/>\n</dict>\n</plist>\n'), reason: name);
        }
        expect(read('macos/Runner/DebugProfile.entitlements'), contains('network.server'));
        // Sentry needs no switch in Info.plist.
        expect(read('ios/Runner/Info.plist'), _infoPlist);
        expect(read('android/app/src/main/AndroidManifest.xml'), _androidManifest);
      });

      test('without macOS there are no entitlements to touch', () async {
        final runs = await build()
            .create(
              request(gitInit: false, platforms: const <FlutterPlatform>{FlutterPlatform.android}),
            )
            .toList();

        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
        expect(Directory(p.join(path(), 'macos')).existsSync(), isFalse);
      });

      test('Crashlytics starts with collection off on every platform', () async {
        final runs = await build()
            .create(request(gitInit: false, crashReporter: CrashReporter.crashlytics))
            .toList();

        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
        for (final plist in <String>['ios/Runner/Info.plist', 'macos/Runner/Info.plist']) {
          expect(read(plist), contains(_crashlyticsPlistOff), reason: plist);
          expect(read(plist), contains('<key>CFBundleName</key>'), reason: plist);
        }
        final manifest = read('android/app/src/main/AndroidManifest.xml');
        expect(
          manifest,
          contains(
            '        android:icon="@mipmap/ic_launcher">\n'
            '        <meta-data\n'
            '            android:name="firebase_crashlytics_collection_enabled"\n'
            '            android:value="false" />\n'
            '        <activity',
          ),
        );
        expect(read('macos/Runner/Release.entitlements'), contains(_networkClient));
      });
    });

    group('crash reporter', () {
      /// The file at [relative] of the new project.
      String read(String relative) =>
          File(p.joinAll(<String>[path(), ...relative.split('/')])).readAsStringSync();

      /// The template file [from] as the app gets it: filled, importing the shared packages.
      String template(String from) => appPackageFile(
        fillProjectTemplate(
          File('$projectTemplateRoot$from').readAsStringSync(),
          package: 'avera_booking',
          date: DateTime(2026, 11, 6),
        ),
        package: 'avera_booking',
      );

      List<List<String>> pubAdds() => <List<String>>[
        for (final process in started)
          if (process.arguments.take(2).join(' ') == 'pub add' &&
              process.workingDirectory == path())
            process.arguments,
      ];

      /// The arguments of the `pub add` in `packages/telemetry`.
      List<String> telemetryAdd() => started
          .singleWhere(
            (process) =>
                process.arguments.take(2).join(' ') == 'pub add' &&
                process.workingDirectory == p.join(path(), 'packages', 'telemetry'),
          )
          .arguments;

      test('Sentry is the default: its reporter, no note', () async {
        final runs = await build().create(request(gitInit: false)).toList();

        expect(read(crashReporterTarget), template(crashReporterFile(CrashReporter.sentry)));
        expect(
          File(p.join(path(), 'lib', '_core', 'telemetry', 'crashlytics_gateway.dart'))
              .existsSync(),
          isFalse,
        );
        // Sentry is the telemetry package's: only its gateway imports it.
        expect(pubAdds().single, isNot(contains('sentry')));
        expect(pubAdds().single, isNot(contains('firebase_core')));
        expect(telemetryAdd(), contains('sentry'));
        expect(runs.last.notes, isEmpty);
      });

      test('Crashlytics: one pub add with Firebase, its files and the flutterfire note', () async {
        final runs = await build()
            .create(request(gitInit: false, crashReporter: CrashReporter.crashlytics))
            .toList();

        final add = pubAdds().single;
        expect(add, <String>[
          'pub',
          'add',
          ...skeletonPubAddArgumentsFor(
            uiPath: 'packages/ui',
            sharedPackagesPath: 'packages',
            crashReporter: CrashReporter.crashlytics,
          ),
        ]);
        expect(add, containsAll(<String>['firebase_core', 'firebase_crashlytics']));
        // Sentry, for Windows and Linux, is the telemetry package's.
        expect(add, isNot(contains('sentry')));
        expect(telemetryAdd(), contains('sentry'));
        for (final MapEntry(key: from, value: to) in crashReporterTemplateFiles(
          CrashReporter.crashlytics,
        ).entries) {
          expect(read(to), template(from), reason: to);
        }
        final output = step(runs.last, CreationStepKind.skeleton).output;
        expect(
          output,
          containsAll(<String>[
            '✎ lib/_core/telemetry/crash_reporter.dart',
            '✎ lib/_core/telemetry/crashlytics_gateway.dart',
            '✎ test/_core/telemetry/crash_reporter_test.dart',
          ]),
        );
        expect(runs.last.notes, <CreationNote>[CreationNote.flutterfireConfigure]);
        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      });

      test('log only: no Sentry package and no Sentry file', () async {
        final runs = await build()
            .create(request(gitInit: false, crashReporter: CrashReporter.logOnly))
            .toList();

        final add = pubAdds().single;
        expect(add, isNot(contains('sentry')));
        expect(add, isNot(contains('firebase_core')));
        expect(read(crashReporterTarget), template(crashReporterFile(CrashReporter.logOnly)));
        for (final relative in <String>[
          '${sharedTelemetryModuleTarget}sentry_gateway.dart',
          '${sharedTelemetryModuleTestTarget}sentry_gateway_test.dart',
          'lib/_core/telemetry/crashlytics_gateway.dart',
        ]) {
          expect(File(p.join(path(), relative)).existsSync(), isFalse, reason: relative);
        }
        expect(read('${sharedTelemetryModuleTarget}telemetry.dart'), isNot(contains('sentry')));
        expect(
          read('${sharedTelemetryModuleTarget}telemetry.dart'),
          copyTelemetryModule(
            File('${telemetryModuleRoot}telemetry.dart').readAsStringSync(),
            importPrefix: sharedTelemetryImportPrefix,
            crashReporter: CrashReporter.logOnly,
          ),
        );
        expect(runs.last.notes, isEmpty);
      });
    });

    test('skeleton copies the telemetry module and its tests into packages/telemetry', () async {
      final runs = await build().create(request(gitInit: false)).toList();

      for (final (from, to) in <(String, String)>[
        for (final file in telemetryModuleFiles)
          ('$telemetryModuleRoot$file', '$sharedTelemetryModuleTarget$file'),
        for (final file in telemetryModuleTestFiles)
          ('$telemetryModuleTestRoot$file', '$sharedTelemetryModuleTestTarget$file'),
      ]) {
        expect(
          File(p.joinAll(<String>[path(), ...to.split('/')])).readAsStringSync(),
          copyTelemetryModule(
            File(from).readAsStringSync(),
            importPrefix: sharedTelemetryImportPrefix,
          ),
          reason: to,
        );
      }
      expect(
        File(p.join(path(), '${sharedTelemetryModuleTarget}telemetry_database.g.dart'))
            .existsSync(),
        isFalse,
      );
      expect(
        File(p.join(path(), '${sharedTelemetryModuleTestTarget}portability_test.dart'))
            .existsSync(),
        isFalse,
      );
      expect(
        step(runs.last, CreationStepKind.skeleton).output,
        containsAll(<String>[
          '✎ ${sharedTelemetryModuleTarget}telemetry.dart',
          '✎ ${sharedTelemetryModuleTestTarget}error_hub_test.dart',
        ]),
      );
    });

    test('skeleton keeps the Sentry DSN out of git', () async {
      await build().create(request(gitInit: false)).toList();
      expect(
        File(p.join(path(), '.gitignore')).readAsStringSync().split('\n'),
        contains('config/sentry.local.json'),
      );

      // Appended to what flutter create wrote, on a line of its own.
      Directory(path()).deleteSync(recursive: true);
      final create = script;
      script = (process) {
        if (isCreate(process)) {
          Directory(process.arguments.last).createSync(recursive: true);
          File(p.join(process.arguments.last, '.gitignore')).writeAsStringSync('.dart_tool/');
        }
        create(process);
      };
      await build().create(request(gitInit: false)).toList();
      expect(
        File(p.join(path(), '.gitignore')).readAsStringSync(),
        startsWith(
          '.dart_tool/\n\n# The Sentry DSN (docs/rules/configuration.md)\nconfig/sentry.local.json\n',
        ),
      );
    });

    test(
      'skeleton keeps the report of the tests out of git, not a feature called reports',
      () async {
        await build().create(request(gitInit: false)).toList();
        final lines = File(p.join(path(), '.gitignore')).readAsStringSync().split('\n');
        expect(lines, contains('/reports/'));
        expect(lines, isNot(contains('reports/')));
      },
    );

    test(
      'skeleton keeps generated code out of git, but not the migrations of the database',
      () async {
        await build().create(request(gitInit: false)).toList();
        expect(
          ignoredByGit(path(), <String>[
            ...generated,
            'packages/database/lib/src/database.g.dart',
            'packages/telemetry/lib/src/telemetry_database.g.dart',
            ...kept,
            'packages/database/lib/src/database.steps.dart',
            'packages/database/drift_schemas/drift_schema_v1.json',
          ]),
          <String>[
            ...generated,
            'packages/database/lib/src/database.g.dart',
            'packages/telemetry/lib/src/telemetry_database.g.dart',
          ],
        );
      },
    );

    test('skeleton names the local files a copy of the project needs', () async {
      await build().create(request(gitInit: false)).toList();
      expect(
        File(p.join(path(), '.worktreeinclude')).readAsStringSync().split('\n'),
        containsAllInOrder(<String>['.env', 'config/*.local.json', 'key.properties']),
      );
    });

    test('skeleton replaces the README of flutter create and brings CI', () async {
      await build().create(request(gitInit: false)).toList();
      expect(File(p.join(path(), 'README.md')).readAsStringSync(), contains('make generate'));
      expect(
        File(p.join(path(), '.github/workflows/ci.yaml')).readAsStringSync(),
        contains('- run: make ci'),
      );
    });

    test('the comments of a bloc skeleton link to the bloc rule', () async {
      await build().create(request(gitInit: false, stateManagement: StateManagement.bloc)).toList();
      final linked = <String>[
        for (final file in Directory(path()).listSync(recursive: true).whereType<File>())
          if (file.readAsStringSync().contains('docs/rules/controllers.md'))
            p.relative(file.path, from: path()),
      ];
      expect(linked, isEmpty);
      expect(
        File(p.join(path(), 'lib/_core/telemetry/error_util.dart')).readAsStringSync(),
        contains('docs/rules/bloc.md'),
      );
    });

    test('skeleton keeps files with secrets out of git', () async {
      await build().create(request(gitInit: false)).toList();
      expect(
        File(p.join(path(), '.gitignore')).readAsStringSync().split('\n'),
        containsAllInOrder(<String>[
          '.env',
          '.env.*',
          '!.env.example',
          'env.g.dart',
          'key.properties',
          '*.jks',
          '*.keystore',
          '*.p8',
          '*.p12',
          '*.mobileprovision',
          'serviceAccountKey.json',
          '*firebase-adminsdk*.json',
        ]),
      );
    });

    test('generate true goes under flutter', () async {
      await build().create(request(gitInit: false)).toList();

      final pubspec = File(p.join(path(), 'pubspec.yaml')).readAsStringSync();
      expect(
        pubspec,
        contains(
          '\nflutter:\n  generate: true\n\n'
          '  # The shimmer of packages/ui loads it as `packages/ui/shaders/shimmer.frag`.\n'
          '  shaders:\n    - packages/ui/shaders/shimmer.frag\n\n  # The following line',
        ),
      );
      // The workspace members, declared right before the dependencies.
      expect(
        pubspec,
        contains(
          'workspace:\n  - packages/ui\n  - packages/analytics\n  - packages/telemetry\n'
          '  - packages/database\n  - packages/api_client\n\ndependencies:\n',
        ),
      );
      // The `flutter:` of the dependencies stays as it was.
      expect(pubspec, contains('dependencies:\n  flutter:\n    sdk: flutter\n'));
      expect('generate: true'.allMatches(pubspec), hasLength(1));
    });

    test('pubspec without flutter section fails the skeleton step', () async {
      script = (process) {
        finish(process);
        if (isCreate(process)) {
          File(p.join(process.arguments.last, 'pubspec.yaml'))
              .writeAsStringSync('name: avera_booking\n\nenvironment:\n  sdk: ^3.10.4\n');
        }
      };
      final runs = await build().create(request(gitInit: false)).toList();

      final skeleton = step(runs.last, CreationStepKind.skeleton);
      expect(skeleton.status, CreationStepStatus.failed);
      expect(skeleton.output.last, 'pubspec.yaml has no flutter: section');
      expect(step(runs.last, CreationStepKind.analyze).status, CreationStepStatus.pending);
      expect(started.map((process) => process.arguments.first), <String>['create']);
    });

    test('a root pubspec without an SDK constraint fails the skeleton step', () async {
      script = (process) {
        finish(process);
        if (isCreate(process)) {
          File(p.join(process.arguments.last, 'pubspec.yaml'))
              .writeAsStringSync('name: avera_booking\n');
        }
      };
      final runs = await build().create(request(gitInit: false)).toList();

      final skeleton = step(runs.last, CreationStepKind.skeleton);
      expect(skeleton.status, CreationStepStatus.failed);
      expect(skeleton.output.last, 'The root pubspec.yaml has no environment: sdk:');
      expect(started.map((process) => process.arguments.first), <String>['create']);
    });

    test('failing step stops the run', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return finish(process);
        Timer.run(() {
          process
            ..emitLine('error • Undefined name')
            ..exit(1);
        });
      };
      final runs = await build().create(request()).toList();

      final analyze = step(runs.last, CreationStepKind.analyze);
      expect(analyze.status, CreationStepStatus.failed);
      expect(analyze.output, <String>['error • Undefined name']);
      expect(analyze.took, isNull);
      expect(step(runs.last, CreationStepKind.firstCommit).status, CreationStepStatus.pending);
      expect(started.map((process) => process.arguments.first), isNot(contains('commit')));
    });

    test('stdout and stderr go into the output in arrival order', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return finish(process);
        Future<void>(() async {
          process.emitLine('one');
          await Future<void>.delayed(Duration.zero);
          process.emitError('two');
          await Future<void>.delayed(Duration.zero);
          process
            ..emitLine('three')
            ..exit(0);
        }).ignore();
      };
      final runs = await build()
          .create(request(template: NewProjectTemplate.plain, gitInit: false))
          .toList();

      expect(step(runs.last, CreationStepKind.analyze).output, <String>['one', 'two', 'three']);
    });

    test('a command that cannot start fails its step with the message', () async {
      final repository = ProjectCreationRepositoryImpl(
        database: database,
        flutter: () async => flutterPath,
        environment: environment,
        writeRules: writeRules,
        loadAsset: (key) => File(key).readAsString(),
        flutterVersion: () async => flutterVersion,
        startProcess: (executable, arguments, {workingDirectory, environment}) =>
            throw const ProcessException('flutter', <String>[], 'No such file or directory'),
      );
      final runs = await repository.create(request()).toList();

      final create = step(runs.last, CreationStepKind.flutterCreate);
      expect(create.status, CreationStepStatus.failed);
      expect(create.output.last, contains('No such file or directory'));
    });

    test('target that appeared fails flutter create', () async {
      Directory(path()).createSync();
      final runs = await build().create(request()).toList();

      expect(started, isEmpty);
      final create = step(runs.last, CreationStepKind.flutterCreate);
      expect(create.status, CreationStepStatus.failed);
      expect(create.output.last, 'The folder already exists');
      expect(
        runs.last.steps.skip(1).map((step) => step.status),
        everyElement(CreationStepStatus.pending),
      );
    });

    test('parent that disappeared fails flutter create', () async {
      parent.deleteSync();
      final runs = await build().create(request()).toList();

      expect(started, isEmpty);
      expect(
        step(runs.last, CreationStepKind.flutterCreate).output.last,
        'The folder does not exist',
      );
    });

    test('Flutter SDK not found', () async {
      flutterPath = null;
      final runs = await build().create(request()).toList();

      expect(started, isEmpty);
      final create = step(runs.last, CreationStepKind.flutterCreate);
      expect(create.status, CreationStepStatus.failed);
      expect(create.output.last, 'Flutter SDK not found');
    });

    test('git not found', () async {
      environment = ShellEnvironment(<String, String>{'PATH': p.join(root.path, 'empty')});
      final runs = await build().create(request()).toList();

      final gitInit = step(runs.last, CreationStepKind.gitInit);
      expect(gitInit.status, CreationStepStatus.failed);
      expect(gitInit.output.last, 'git not found');
      expect(step(runs.last, CreationStepKind.skeleton).status, CreationStepStatus.pending);
      expect(started.map((process) => process.arguments.first), <String>['create']);
    });

    test('stop kills the running command', () async {
      script = (process) {
        if (process.arguments.take(2).join(' ') != 'pub add') finish(process);
      };
      final repository = build();
      final runs = <CreationRun>[];
      final done = repository.create(request()).listen(runs.add).asFuture<void>();
      await until(() => started.any((process) => process.arguments.first == 'pub'));

      await repository.stop();
      await done;

      final pubAdd = started.last;
      expect(pubAdd.arguments.take(2), <String>['pub', 'add']);
      expect(pubAdd.stopped, isTrue);
      final skeleton = step(runs.last, CreationStepKind.skeleton);
      expect(skeleton.status, CreationStepStatus.failed);
      expect(skeleton.output.last, 'Stopped');
      expect(step(runs.last, CreationStepKind.analyze).status, CreationStepStatus.pending);
      expect(step(runs.last, CreationStepKind.firstCommit).status, CreationStepStatus.pending);
      expect(started, hasLength(3));
    });

    test('stop never throws', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return finish(process);
        process.stopError = StateError('the group would not die');
      };
      final repository = build();
      final runs = <CreationRun>[];
      final done = repository
          .create(request(template: NewProjectTemplate.plain, gitInit: false))
          .listen(runs.add)
          .asFuture<void>();
      await until(() => started.length == 2);

      await repository.stop();
      await done;

      expect(step(runs.last, CreationStepKind.analyze).output.last, 'Stopped');
      // Nothing is running.
      await repository.stop();
      await repository.dispose();
    });

    test('cancel kills the command', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') finish(process);
      };
      final subscription = build().create(request()).listen(null);
      await until(() => started.any((process) => process.arguments.first == 'analyze'));

      await subscription.cancel();

      expect(started.last.stopped, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(started.last.arguments, <String>['analyze']);
    });

    test('dispose kills the running command', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') finish(process);
      };
      final repository = build();
      final runs = <CreationRun>[];
      final done = repository.create(request()).listen(runs.add).asFuture<void>();
      await until(() => started.any((process) => process.arguments.first == 'analyze'));
      final before = runs.length;

      await repository.dispose();
      await done;

      expect(started.last.stopped, isTrue);
      expect(started.last.arguments, <String>['analyze']);
      expect(runs, hasLength(before));
    });

    test('output is bounded', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return finish(process);
        Timer.run(() {
          for (var i = 1; i <= 1000; i++) {
            process.emitLine('line $i');
          }
          process.exit(0);
        });
      };
      final runs = await build()
          .create(request(template: NewProjectTemplate.plain, gitInit: false))
          .toList();

      final output = step(runs.last, CreationStepKind.analyze).output;
      expect(output, hasLength(kCreationOutputKept));
      expect(kCreationOutputKept, 200);
      expect(output.first, 'line 801');
      expect(output.last, 'line 1000');
    });

    test('the rules step writes the rules before the first commit and lists them', () async {
      bool? rulesAtAdd;
      script = (process) {
        if (process.executable == git() && process.arguments.first == 'add') {
          rulesAtAdd = Directory(p.join(path(), 'docs', 'rules')).existsSync();
        }
        finish(process);
      };

      final runs = await build().create(request()).toList();

      expect(rulesWritten, <String>[path()]);
      // A control project (the default) leaves out the bloc rule.
      expect(rulesLeftOut, <Set<String>>[
        <String>{'bloc'},
      ]);
      expect(rulesAtAdd, isTrue);
      expect(step(runs.last, CreationStepKind.rules).output, <String>['✎ docs/rules/a.md']);
      final kinds = runs.last.steps.map((step) => step.kind).toList();
      expect(
        kinds.indexOf(CreationStepKind.rules),
        kinds.indexOf(CreationStepKind.firstCommit) - 1,
      );
    });

    group('a team of agents', () {
      String read(String file) => File(p.join(path(), file)).readAsStringSync();
      bool has(String file) => File(p.join(path(), file)).existsSync();

      test('is written after the rules, before the first commit, and listed', () async {
        bool? teamAtAdd;
        script = (process) {
          if (process.executable == git() && process.arguments.first == 'add') {
            teamAtAdd = has('docs/team.md');
          }
          finish(process);
        };

        final runs = await build()
            .create(request(team: const {TeamRole.developer, TeamRole.tester}))
            .toList();

        expect(teamAtAdd, isTrue);
        expect(step(runs.last, CreationStepKind.rules).output, <String>[
          '✎ docs/rules/a.md',
          '✎ .claude/agents/developer.md',
          '✎ .claude/agents/tester.md',
          '✎ docs/team.md',
        ]);
        expect(read('.claude/agents/developer.md'), startsWith('---\nname: developer\n'));
        expect(read('docs/team.md'), contains('avera_booking'));
        expect(has('.claude/agents/code-reviewer.md'), isFalse);
        expect(has('docs/notion.md'), isFalse);
        expect(read('AGENTS.md'), contains('docs/team.md'));
        expect(read('CLAUDE.md'), '@AGENTS.md\n');
        expect(runs.last.notes, isEmpty);
      });

      test('with a board gets its description, and the user is told to connect Notion', () async {
        final runs = await build()
            .create(
              request(
                crashReporter: CrashReporter.crashlytics,
                team: const {TeamRole.productOwner},
                notionBoard: true,
              ),
            )
            .toList();

        expect(read('docs/notion.md'), contains('avera_booking'));
        expect(read('AGENTS.md'), contains('docs/notion.md'));
        expect(runs.last.notes, <CreationNote>[
          CreationNote.flutterfireConfigure,
          CreationNote.connectNotion,
        ]);
      });

      test('of a monorepo stands at the root of the workspace', () async {
        await build()
            .create(
              monorepo(template: NewProjectTemplate.plain, team: const {TeamRole.codeReviewer}),
            )
            .toList();

        final root = p.join(parent.path, 'shop');
        for (final file in <String>['.claude/agents/code-reviewer.md', 'docs/team.md']) {
          expect(File(p.join(root, file)).existsSync(), isTrue, reason: file);
        }
        final found = Directory(root)
            .listSync(recursive: true)
            .where((entry) => p.basename(entry.path) == 'team.md');
        expect(found, hasLength(1));
      });

      test('without one nothing of it is there', () async {
        await build().create(request()).toList();

        expect(has('docs/team.md'), isFalse);
        expect(has('docs/notion.md'), isFalse);
        expect(Directory(p.join(path(), '.claude', 'agents')).existsSync(), isFalse);
      });
    });

    group('Liquid Glass', () {
      setUp(() => script = withPlatformFiles(finish));

      List<String> pubAdd(String app) => started
          .firstWhere(
            (process) =>
                process.arguments.take(2).join(' ') == 'pub add' && process.workingDirectory == app,
          )
          .arguments;

      /// The files below [root] that say something of glass.
      List<String> withGlass(String root) => <String>[
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File &&
              RegExp('glass|g1455', caseSensitive: false).hasMatch(file.readAsStringSync()))
            p.relative(file.path, from: root),
      ]..sort();

      const code = <String>[
        'ios/Runner/AppDelegate.swift',
        'lib/_core/glass/clear_of_glass.dart',
        'lib/_core/glass/floating_glass.dart',
        'lib/_core/glass/glass_panels_host.dart',
        'lib/_core/glass/glass_setting.dart',
        'lib/initialization/data/initialization.dart',
        'lib/initialization/data/initialize_dependencies.dart',
        'lib/initialization/models/dependencies.dart',
        'lib/initialization/widget/app.dart',
        'test/_core/glass/fake_glass_platform.dart',
        'test/_core/glass/glass_test.dart',
      ];

      test('brings its code, its package, its rule and the Swift part', () async {
        final runs = await build().create(request(liquidGlass: true)).toList();

        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
        expect(
          withGlass(path()),
          unorderedEquals(<String>[...code, 'AGENTS.md', 'docs/rules/liquid-glass.md']),
        );
        expect(pubAdd(path()), contains('g1455'));
        expect(step(runs.last, CreationStepKind.rules).output, <String>[
          '✎ docs/rules/a.md',
          '✎ docs/rules/liquid-glass.md',
        ]);
        expect(
          step(runs.last, CreationStepKind.skeleton).output,
          containsAll(<String>[
            '✎ lib/_core/glass/floating_glass.dart',
            '✎ ios/Runner/AppDelegate.swift',
          ]),
        );
        final rule = File(p.join(path(), 'docs/rules/liquid-glass.md')).readAsStringSync();
        expect(rule, contains('package:avera_booking/_core/glass/'));
        expect(rule, isNot(contains('{{')));
        expect(File(p.join(path(), 'CLAUDE.md')).readAsStringSync(), '@AGENTS.md\n');
      });

      test('of a monorepo: the code in the app, the rule at the root', () async {
        await build().create(monorepo(liquidGlass: true)).toList();

        final root = p.join(parent.path, 'shop');
        expect(
          withGlass(root),
          unorderedEquals(<String>[
            for (final file in code) 'apps/app/$file',
            'AGENTS.md',
            'docs/rules/liquid-glass.md',
          ]),
        );
        expect(
          File(p.join(root, 'docs/rules/liquid-glass.md')).readAsStringSync(),
          contains('package:shop_app/_core/glass/'),
        );
        expect(pubAdd(p.join(root, 'apps', 'app')), contains('g1455'));
      });

      test('stands without the built-in rules', () async {
        ruleNames = const <String>[];

        final runs = await build().create(request(liquidGlass: true)).toList();

        expect(step(runs.last, CreationStepKind.rules).output, <String>[
          '✎ docs/rules/liquid-glass.md',
        ]);
        expect(
          File(p.join(path(), 'AGENTS.md')).readAsStringSync(),
          contains('docs/rules/liquid-glass.md'),
        );
      });

      for (final (name, build_) in <(String, NewProjectRequest Function())>[
        ('not asked for', request),
        (
          'without iOS',
          () => request(
            liquidGlass: true,
            platforms: const <FlutterPlatform>{FlutterPlatform.android, FlutterPlatform.macos},
          ),
        ),
        (
          'the empty template',
          () => request(liquidGlass: true, template: NewProjectTemplate.plain),
        ),
        ('a package', () => request(liquidGlass: true, type: FlutterProjectType.package)),
      ]) {
        test('$name: nothing of it', () async {
          await build().create(build_()).toList();

          expect(withGlass(path()), isEmpty);
          expect(started.expand((process) => process.arguments), isNot(contains('g1455')));
        });
      }

      for (final (name, change) in <(String, void Function(File file))>[
        ('of another layout', (file) => file.writeAsStringSync('import Flutter\n')),
        ('that is missing', (file) => file.deleteSync()),
      ]) {
        test('an AppDelegate $name stops the creation and is named', () async {
          script = (process) {
            withPlatformFiles(finish)(process);
            if (isCreate(process)) {
              change(File(p.join(process.arguments.last, 'ios/Runner/AppDelegate.swift')));
            }
          };

          final runs = await build().create(request(liquidGlass: true)).toList();

          final skeleton = step(runs.last, CreationStepKind.skeleton);
          expect(skeleton.status, CreationStepStatus.failed);
          expect(runs.last.toString(), contains('ios/Runner/AppDelegate.swift'));
        });
      }
    });

    test('a bloc project leaves out the controllers rule', () async {
      await build().create(request(stateManagement: StateManagement.bloc)).toList();

      expect(rulesLeftOut, <Set<String>>[
        <String>{'controllers'},
      ]);
    });

    for (final type in <FlutterProjectType>[
      FlutterProjectType.package,
      FlutterProjectType.plugin,
      FlutterProjectType.packageFfi,
    ]) {
      test('a ${type.template} leaves out both state management rules', () async {
        await build()
            .create(request(type: type, gitInit: false, stateManagement: StateManagement.bloc))
            .toList();

        expect(rulesLeftOut, <Set<String>>[
          <String>{'controllers', 'bloc'},
        ]);
      });
    }

    test('a module gets the rule of its state management', () async {
      await build()
          .create(
            request(
              type: FlutterProjectType.module,
              gitInit: false,
              stateManagement: StateManagement.bloc,
            ),
          )
          .toList();

      expect(rulesLeftOut, <Set<String>>[
        <String>{'controllers'},
      ]);
    });

    test('no rule written lists nothing', () async {
      ruleNames = const <String>[];

      final runs = await build().create(request()).toList();

      expect(step(runs.last, CreationStepKind.rules).output, isEmpty);
      expect(step(runs.last, CreationStepKind.rules).status, CreationStepStatus.done);
    });

    test('flutter create failure runs nothing else', () async {
      script = (process) {
        if (!isCreate(process)) return finish(process);
        Timer.run(() {
          process
            ..emitError('Could not create')
            ..exit(1);
        });
      };
      final runs = await build().create(request()).toList();

      expect(step(runs.last, CreationStepKind.flutterCreate).status, CreationStepStatus.failed);
      expect(started, hasLength(1));
    });
  });

  Future<void> addProject(String path, DateTime? openedAt) => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(
          path: path,
          name: p.basename(path),
          lastOpenedAt: .new(openedAt),
        ),
      );

  group('checkTarget', () {
    test('a free name', () async {
      expect(await build().checkTarget(root.path, 'app'), isNull);
    });

    test('an existing empty folder', () async {
      Directory(p.join(root.path, 'app')).createSync();
      expect(await build().checkTarget(root.path, 'app'), TargetProblem.exists);
    });

    test('an existing file', () async {
      File(p.join(root.path, 'app')).writeAsStringSync('');
      expect(await build().checkTarget(root.path, 'app'), TargetProblem.exists);
    });

    test('a missing parent', () async {
      expect(
        await build().checkTarget(p.join(root.path, 'nope'), 'app'),
        TargetProblem.parentMissing,
      );
    });
  });

  group('defaultParent', () {
    test('prefers the last opened project', () async {
      final older = Directory(p.join(root.path, 'older'))..createSync();
      final newer = Directory(p.join(root.path, 'newer'))..createSync();
      await addProject(p.join(older.path, 'a'), DateTime(2026, 1, 1));
      await addProject(p.join(newer.path, 'b'), DateTime(2026, 2, 1));
      await addProject(p.join(root.path, 'never', 'c'), null);
      expect(await build().defaultParent(), newer.path);
    });

    test("falls back to home when the last project's parent is gone", () async {
      await addProject(p.join(root.path, 'gone', 'a'), DateTime(2026, 1, 1));
      Directory(p.join(root.path, 'home')).createSync();
      expect(await build().defaultParent(), p.join(root.path, 'home'));
    });

    test('falls back to home when the projects cannot be read', () async {
      await database.customStatement('DROP TABLE ${database.projectsTable.actualTableName}');
      expect(await build().defaultParent(), p.join(root.path, 'home'));
    });

    test('without projects: ~/StudioProjects if it exists, else home', () async {
      final home = p.join(root.path, 'home');
      Directory(home).createSync();
      expect(await build().defaultParent(), home);
      Directory(p.join(home, 'StudioProjects')).createSync();
      expect(await build().defaultParent(), p.join(home, 'StudioProjects'));
    });
  });

  group('monorepo', () {
    String root() => p.join(parent.path, 'shop');
    String read(String relative) =>
        File(p.joinAll(<String>[root(), ...relative.split('/')])).readAsStringSync();
    bool exists(String relative) =>
        FileSystemEntity.typeSync(p.joinAll(<String>[root(), ...relative.split('/')])) !=
        FileSystemEntityType.notFound;
    Future<String> asset(String key) => File(key).readAsString();

    test('monorepo workspace step writes the root', () async {
      final runs = await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      expect(step(runs.last, CreationStepKind.workspace).status, CreationStepStatus.done);
      expect(read('pubspec.yaml'), monorepoRootPubspec(name: 'shop', sdkConstraint: '^3.14.0'));
      for (final relative in monorepoTemplateFiles) {
        expect(
          read(relative),
          (await asset('$monorepoTemplateRoot$relative')).replaceAll('{{package}}', 'shop'),
          reason: relative,
        );
      }
      expect(
        read('analysis_options.yaml'),
        await asset('${projectTemplateRoot}analysis_options.yaml'),
      );
      expect(read('CHANGELOG.md'), contains('## [1.0.0] - 2026-11-06'));
      expect(read('.github/workflows/ci.yaml'), contains('- run: make ci'));
      expect(exists('tool/dart/rename_project.dart'), isFalse);
      expect(exists('tool/dart/check_release.dart'), isTrue);
      expect(exists('tool/dart/check_release_allowed.txt'), isTrue);
      expect(exists('lib'), isFalse);
      expect(read('.gitignore'), contains('.dart_tool/'));
    });

    test('monorepo keeps the generated code of every member out of git', () async {
      await build().create(monorepo()).toList();
      final shop = p.join(parent.path, 'shop');
      List<String> inFolder(String folder, List<String> paths) => <String>[
        for (final path in paths) '$folder/$path',
      ];
      expect(
        ignoredByGit(shop, <String>[
          ...inFolder('apps/app', <String>[...generated, ...kept]),
          'packages/orders/lib/src/order.freezed.dart',
          'packages/database/lib/src/database.g.dart',
          'packages/database/lib/src/database.steps.dart',
        ]),
        <String>[
          ...inFolder('apps/app', generated),
          'packages/orders/lib/src/order.freezed.dart',
          'packages/database/lib/src/database.g.dart',
        ],
      );
    });

    test('a shared package keeps its generated code out of git by itself', () async {
      // A monorepo made before its root ignored generated code gets these packages with an app.
      await build().create(monorepo()).toList();
      final shop = p.join(parent.path, 'shop');
      File(p.join(shop, '.gitignore')).deleteSync();
      const files = <String>[
        'packages/database/lib/src/database.g.dart',
        'packages/telemetry/lib/src/telemetry_database.g.dart',
      ];
      expect(ignoredByGit(shop, files), files);
    });

    test('monorepo flutter create runs in apps/<folder>', () async {
      await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      expect(started.first.arguments, <String>[
        'create',
        '--template',
        'app',
        '--org',
        'com.example',
        '--project-name',
        'shop_app',
        '--platforms',
        'ios,android,macos,web,windows,linux',
        '--no-pub',
        p.join(root(), 'apps', 'app'),
      ]);
      expect(started.first.workingDirectory, root());
    });

    test('member pubspec joins the workspace', () async {
      await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      final pubspec = read('apps/app/pubspec.yaml');
      expect(pubspec, contains('environment:\n  sdk: ^3.14.0\n\nresolution: workspace\n'));
      expect(pubspec, isNot(contains('^3.10.4')));
    });

    test('the monorepo app may open outgoing connections on macOS', () async {
      script = withPlatformFiles(finish);
      await build().create(monorepo()).toList();

      for (final name in <String>['DebugProfile', 'Release']) {
        expect(
          read('apps/app/macos/Runner/$name.entitlements'),
          contains(_networkClient),
          reason: name,
        );
      }
    });

    test('monorepo skeleton', () async {
      final runs = await build().create(monorepo()).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(exists('apps/app/lib/main.dart'), isTrue);
      // The module, the database and the HTTP client are shared packages; the app keeps its glue.
      expect(exists('apps/app/lib/_core/api_client'), isFalse);
      expect(exists('apps/app/lib/_core/database'), isFalse);
      expect(exists('apps/app/lib/_core/telemetry/telemetry.dart'), isFalse);
      expect(exists('apps/app/test/_core/telemetry'), isFalse);
      for (final name in const <String>['ui', 'telemetry', 'database', 'api_client']) {
        expect(exists('packages/$name/pubspec.yaml'), isTrue, reason: name);
      }
      for (final relative in sharedPackageTemplateFiles) {
        expect(exists(relative), isTrue, reason: relative);
      }
      for (final relative in sharedPackageTemplateFiles.where((f) => f.endsWith('.dart'))) {
        expect(read(relative), isNot(contains('package:shop')), reason: relative);
      }
      expect(
        read('packages/api_client/lib/src/middleware/logger_mw.dart'),
        contains("import 'package:api_client/src/middleware.dart';"),
      );
      for (final file in telemetryModuleFiles) {
        expect(exists('$sharedTelemetryModuleTarget$file'), isTrue, reason: file);
      }
      for (final file in telemetryModuleTestFiles) {
        expect(exists('$sharedTelemetryModuleTestTarget$file'), isTrue, reason: file);
      }
      expect(
        read('packages/telemetry/lib/src/telemetry.dart'),
        contains("export 'package:telemetry/src/error_hub.dart';"),
      );
      expect(read(crashReporterConfigPath), crashReporterConfig(CrashReporter.sentry));
      expect(read(analyticsConfigPath), analyticsConfig(AnalyticsService.logOnly));
      for (final to in analyticsPackageFiles(AnalyticsService.logOnly).values) {
        expect(exists(to), isTrue, reason: to);
      }
      expect(read('packages/analytics/pubspec.yaml'), contains('environment:\n  sdk: ^3.10.4\n'));
      for (final name in sharedPackages) {
        final pubspec = read('packages/$name/pubspec.yaml');
        expect(pubspec, contains('environment:\n  sdk: ^3.14.0\n'), reason: name);
        expect('resolution: workspace'.allMatches(pubspec), hasLength(1), reason: name);
      }
      // The glue sits in the app and imports the packages.
      for (final file in projectTemplateAppFiles.where(
        (file) => file.startsWith('lib/_core/telemetry/'),
      )) {
        expect(exists('apps/app/$file'), isTrue, reason: file);
      }
      expect(exists('apps/app/$crashReporterTarget'), isTrue);
      expect(
        read('apps/app/lib/_core/telemetry/telemetry_setup_io.dart'),
        contains("import 'package:telemetry/telemetry.dart';"),
      );
      expect(
        read('apps/app/lib/_core/telemetry/expected_failure.dart'),
        allOf(
          contains("import 'package:api_client/api_client.dart';"),
          contains(
            "<String>{'shop_app', 'ui', 'analytics', 'telemetry', 'database', 'api_client'}",
          ),
        ),
      );
      expect(read('apps/app/.gitignore'), contains('config/sentry.local.json'));
      expect(read('apps/app/.gitignore'), contains('\n/reports/\n'));
      expect(read('.worktreeinclude'), contains('\nconfig/*.local.json\n'));
      expect(read('apps/app/.worktreeinclude'), contains('\nconfig/*.local.json\n'));
      expect(read('README.md'), contains('A monorepo'));
      expect(read('apps/app/README.md'), startsWith('# shop_app\n'));
      // `make run` passes the root's config/sentry.local.json.
      expect(read('.gitignore'), contains('\nconfig/sentry.local.json\n'));
      expect(read('.gitignore'), contains('\n.env\n'));
      expect(exists('lib'), isFalse);
      expect(read('apps/app/lib/main.dart'), contains("import 'package:shop_app/"));
      for (final relative in projectTemplateUiFiles) {
        expect(exists(relative), isTrue, reason: relative);
      }
      final pubspec = read('apps/app/pubspec.yaml');
      expect(pubspec, contains('\nflutter:\n  generate: true\n\n'));
      expect(pubspec, isNot(contains('shaders:')));
      expect(pubspec, isNot(contains('workspace:\n  - packages/ui')));
      // packages/ui keeps its template's SDK constraint: on the root's (3.14 and newer) its
      // private fields trip `prefer_initializing_formals`, which the one-app template must not
      // change for. A workspace resolves members with different lower bounds.
      final ui = read('packages/ui/pubspec.yaml');
      expect(ui, contains('environment:\n  sdk: ^3.10.4\n'));
      expect(ui, isNot(contains('^3.14.0')));
      expect('resolution: workspace'.allMatches(ui), hasLength(1));
      expect(ui, contains('shaders/shimmer.frag'));
      expect(
        step(runs.last, CreationStepKind.skeleton).output,
        containsAll(<String>[
          '✎ apps/app/lib/main.dart',
          '✎ packages/ui/lib/ui.dart',
          '✎ packages/telemetry/lib/telemetry.dart',
          '✎ packages/telemetry/lib/src/error_hub.dart',
          '✎ packages/telemetry/test/error_hub_test.dart',
          '✎ packages/database/lib/src/database.dart',
          '✎ packages/api_client/lib/src/expected_exception.dart',
          '✎ $crashReporterConfigPath',
        ]),
      );

      final dart = p.join(p.dirname(_flutter), 'dart');
      expect(
        started
            .skip(1)
            .map(
              (process) => <Object?>[
                process.executable,
                process.arguments,
                process.workingDirectory,
              ],
            ),
        <List<Object?>>[
          <Object?>[
            _flutter,
            <String>[
              'pub',
              'add',
              ...skeletonPubAddArgumentsFor(
                uiPath: '../../packages/ui',
                analyticsPath: '../../packages/analytics',
                sharedPackagesPath: '../../packages',
              ),
            ],
            p.join(root(), 'apps', 'app'),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', 'material_ui'],
            p.join(root(), 'packages', 'ui'),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.logOnly)],
            p.join(root(), 'packages', 'analytics'),
          ],
          for (final name in sharedPackages)
            <Object?>[
              _flutter,
              <String>['pub', 'add', ...sharedPackagePubAddArguments(name)],
              p.join(root(), 'packages', name),
            ],
          <Object?>[
            _flutter,
            <String>['pub', 'add', 'dev:build_runner'],
            root(),
          ],
          <Object?>[
            _flutter,
            <String>['pub', 'get'],
            root(),
          ],
          <Object?>[
            dart,
            <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
            root(),
          ],
          <Object?>[
            dart,
            <String>['fix', '--apply', '--code=directives_ordering'],
            root(),
          ],
          <Object?>[
            dart,
            <String>['format', '.'],
            root(),
          ],
          <Object?>[
            _flutter,
            <String>['analyze'],
            root(),
          ],
        ],
      );
    });

    test('a log-only monorepo keeps Sentry out of the telemetry package', () async {
      final runs = await build()
          .create(
            NewProjectRequest(
              name: 'shop',
              org: 'com.example',
              parent: parent.path,
              gitInit: false,
              structure: ProjectStructure.monorepo,
              crashReporter: CrashReporter.logOnly,
            ),
          )
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(read(crashReporterConfigPath), crashReporterConfig(CrashReporter.logOnly));
      expect(exists('${sharedTelemetryModuleTarget}sentry_gateway.dart'), isFalse);
      expect(read('${sharedTelemetryModuleTarget}telemetry.dart'), isNot(contains('sentry')));
      final telemetryAdd = started.singleWhere(
        (process) => process.workingDirectory == p.join(root(), 'packages', 'telemetry'),
      );
      expect(telemetryAdd.arguments, <String>[
        'pub',
        'add',
        ...sharedPackagePubAddArguments('telemetry', crashReporter: CrashReporter.logOnly),
      ]);
      expect(telemetryAdd.arguments, isNot(contains('sentry')));
    });

    test('monorepo target check', () async {
      Directory(root()).createSync();
      final runs = await build().create(monorepo()).toList();

      final workspace = step(runs.last, CreationStepKind.workspace);
      expect(workspace.status, CreationStepStatus.failed);
      expect(workspace.output.last, 'The folder already exists');
      expect(started, isEmpty);

      Directory(root()).deleteSync();
      started.clear();
      final again = await build().create(monorepo(template: NewProjectTemplate.plain)).toList();
      expect(again.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(started.first.arguments.first, 'create');
      expect(started.first.arguments.last, p.join(root(), 'apps', 'app'));
    });

    test('members inherit the root analysis options', () async {
      await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      expect(read('apps/app/analysis_options.yaml'), 'include: ../../analysis_options.yaml\n');
    });

    test('empty monorepo runs pub get in the root', () async {
      final runs = await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.workspace,
        CreationStepKind.flutterCreate,
        CreationStepKind.pubGet,
        CreationStepKind.analyze,
        CreationStepKind.rules,
      ]);
      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(started.map((process) => process.arguments.join(' ')), contains('pub get'));
      expect(started[1].workingDirectory, root());
      expect(exists('packages/ui'), isFalse);
    });

    test('unknown Dart version fails the workspace step', () async {
      dartVersion = null;
      final runs = await build().create(monorepo()).toList();

      final workspace = step(runs.last, CreationStepKind.workspace);
      expect(workspace.status, CreationStepStatus.failed);
      expect(workspace.output.last, 'Dart version unknown');
      expect(exists('pubspec.yaml'), isFalse);
    });

    test('sdk constraint comes from the SDKs Dart', () async {
      dartVersion = '3.15.2';
      await build().create(monorepo(template: NewProjectTemplate.plain)).toList();

      expect(read('pubspec.yaml'), contains('sdk: ^3.15.0'));
      expect(read('apps/app/pubspec.yaml'), contains('sdk: ^3.15.0'));
    });
  });

  group('add member', () {
    const lockBefore = 'lock before\n';

    /// What the fake `git check-ignore -q pubspec.lock` answers.
    var lockIgnored = false;
    String root() => p.join(parent.path, 'shop');
    String file(String relative) => p.joinAll(<String>[root(), ...relative.split('/')]);
    String read(String relative) => File(file(relative)).readAsStringSync();
    bool exists(String relative) =>
        FileSystemEntity.typeSync(file(relative)) != FileSystemEntityType.notFound;
    String dart() => p.join(p.dirname(_flutter), 'dart');

    /// A monorepo on disk: the root `pubspec.yaml` (with `build_runner` when [buildRunner]),
    /// `packages/ui`, the shared packages with the crash reporter [reporter] and, when [lock], a
    /// `pubspec.lock`.
    void monorepoOnDisk({
      bool buildRunner = true,
      bool lock = true,
      CrashReporter reporter = CrashReporter.sentry,
      AnalyticsService? analytics = AnalyticsService.logOnly,
    }) {
      Directory(file('packages/ui')).createSync(recursive: true);
      if (analytics != null) {
        Directory(file('packages/analytics')).createSync(recursive: true);
        File(file('packages/analytics/pubspec.yaml')).writeAsStringSync('name: analytics\n');
        File(file(analyticsConfigPath)).writeAsStringSync(analyticsConfig(analytics));
      }
      File(file('pubspec.yaml')).writeAsStringSync(
        '${monorepoRootPubspec(name: 'shop', sdkConstraint: '^3.14.0')}'
        '${buildRunner ? '\ndev_dependencies:\n  build_runner: ^2.11.0\n' : ''}',
      );
      File(file('packages/ui/pubspec.yaml')).writeAsStringSync('name: ui\n');
      for (final name in sharedPackages) {
        Directory(file('packages/$name')).createSync(recursive: true);
        File(file('packages/$name/pubspec.yaml')).writeAsStringSync('name: $name\n');
      }
      File(file(crashReporterConfigPath)).writeAsStringSync(crashReporterConfig(reporter));
      if (lock) File(file('pubspec.lock')).writeAsStringSync(lockBefore);
    }

    /// The `pub add` of an added app with the skeleton and [reporter].
    List<String> memberPubAdd([CrashReporter reporter = CrashReporter.sentry]) => <String>[
      'pub',
      'add',
      ...skeletonPubAddArgumentsFor(
        uiPath: '../../packages/ui',
        analyticsPath: '../../packages/analytics',
        sharedPackagesPath: '../../packages',
        crashReporter: reporter,
      ),
    ];

    NewMemberRequest member({
      MemberKind kind = MemberKind.flutterApp,
      String folder = 'admin',
      NewProjectTemplate template = NewProjectTemplate.architecture,
      bool gitRepo = true,
    }) => NewMemberRequest(
      projectId: 1,
      projectPath: root(),
      kind: kind,
      folder: folder,
      packageName: 'shop_$folder',
      org: 'com.example',
      platforms: const <FlutterPlatform>{FlutterPlatform.macos},
      template: template,
      gitRepo: gitRepo,
    );

    bool isPub(ScriptedDaemonProcess process) => process.arguments.first == 'pub';

    /// [finish], with `dart create` writing its `pubspec.yaml` and `bin/` and every `pub` command
    /// rewriting the root's lock, the way a resolution does.
    void resolving(ScriptedDaemonProcess process) {
      if (process.executable == dart() && process.arguments.first == 'create') {
        final dir = process.arguments.last;
        final name = p.basename(dir);
        Directory(p.join(dir, 'bin')).createSync(recursive: true);
        Directory(p.join(dir, '.dart_tool')).createSync(recursive: true);
        File(p.join(dir, 'pubspec.yaml')).writeAsStringSync(
          'name: $name\n\nenvironment:\n  sdk: ^3.10.4\n\ndependencies:\n  path: ^1.0.0\n',
        );
        File(p.join(dir, 'bin', '$name.dart'))
            .writeAsStringSync("import 'package:$name/$name.dart';\n");
        File(p.join(dir, '.dart_tool', 'x.dart'))
            .writeAsStringSync("import 'package:$name/$name.dart';\n");
        File(p.join(dir, 'analysis_options.yaml'))
            .writeAsStringSync('include: package:lints/recommended.yaml\n');
      }
      if (isPub(process)) File(file('pubspec.lock')).writeAsStringSync('lock after\n');
      if (process.executable == git() && process.arguments.first == 'check-ignore') {
        // `check-ignore -q` prints nothing: 0 is ignored, 1 is not.
        Timer.run(() => process.exit(lockIgnored ? 0 : 1));
        return;
      }
      finish(process);
    }

    /// Runs real git in the root and expects it to succeed; returns its stdout.
    String gitIn(List<String> arguments) {
      final result = Process.runSync('git', arguments, workingDirectory: root());
      expect(result.exitCode, 0, reason: '${arguments.join(' ')}: ${result.stderr}');
      return '${result.stdout}';
    }

    /// Makes the root a real git repository with everything in it committed, and lets the fake
    /// git run the real one.
    void realGit() {
      gitIn(<String>['init', '-q']);
      gitIn(<String>['config', 'user.email', 'test@example.com']);
      gitIn(<String>['config', 'user.name', 'Test']);
      gitIn(<String>['config', 'commit.gpgsign', 'false']);
      gitIn(<String>['add', '-A']);
      gitIn(<String>['commit', '-q', '-m', 'Initial commit']);
      script = (process) {
        if (process.executable != git()) return resolving(process);
        final result = Process.runSync(
          'git',
          process.arguments,
          workingDirectory: process.workingDirectory,
        );
        Timer.run(() => process.exit(result.exitCode));
      };
    }

    /// The subject and files of the last commit.
    List<String> lastCommit() =>
        gitIn(<String>['show', '--name-only', '--format=%s', 'HEAD']).trim().split('\n');

    final noGit = Process.runSync('git', <String>['--version']).exitCode == 0 ? false : 'no git';

    /// The processes started, as `[executable, arguments, workingDirectory]`.
    List<List<Object?>> commands() => <List<Object?>>[
      for (final process in started)
        <Object?>[process.executable, process.arguments, process.workingDirectory],
    ];

    setUp(() {
      monorepoOnDisk();
      lockIgnored = false;
      script = resolving;
    });

    test('an app added to a bloc monorepo gets the bloc skeleton', () async {
      File(file('apps/app/pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: shop_app\ndependencies:\n  flutter_bloc: ^9.1.1\n');

      await build().addMember(member()).toList();

      expect(File(file('apps/admin/lib/_core/telemetry/bloc_observer.dart')).existsSync(), isTrue);
      expect(
        File(file('apps/admin/lib/_core/telemetry/controller_observer.dart')).existsSync(),
        isFalse,
      );
      final pubAdd = commands().firstWhere(
        (command) => (command[1]! as List<String>).take(2).join(' ') == 'pub add',
      );
      expect(pubAdd[1], containsAll(<String>['bloc', 'flutter_bloc', 'bloc_concurrency']));
    });

    test('add flutter app with the skeleton', () async {
      final runs = await build().addMember(member()).toList();

      expect(runs.first.steps.map((step) => step.status), everyElement(CreationStepStatus.pending));
      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.memberCreate,
        CreationStepKind.skeleton,
        CreationStepKind.commit,
        CreationStepKind.analyze,
      ]);
      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      final admin = file('apps/admin');
      expect(commands(), <List<Object?>>[
        <Object?>[
          _flutter,
          <String>[
            'create',
            '--template',
            'app',
            '--org',
            'com.example',
            '--project-name',
            'shop_admin',
            '--platforms',
            'macos',
            '--no-pub',
            admin,
          ],
          root(),
        ],
        <Object?>[_flutter, memberPubAdd(), admin],
        <Object?>[
          _flutter,
          <String>['pub', 'get'],
          root(),
        ],
        <Object?>[
          dart(),
          <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
          root(),
        ],
        <Object?>[
          dart(),
          <String>['fix', '--apply', '--code=directives_ordering'],
          admin,
        ],
        <Object?>[
          dart(),
          <String>['format', '.'],
          admin,
        ],
        <Object?>[
          git(),
          <String>['check-ignore', '-q', 'pubspec.lock'],
          root(),
        ],
        <Object?>[
          git(),
          <String>['add', 'apps/admin', 'pubspec.lock'],
          root(),
        ],
        <Object?>[
          git(),
          <String>['commit', '-m', 'Add Flutter app admin', '--', 'apps/admin', 'pubspec.lock'],
          root(),
        ],
        <Object?>[
          _flutter,
          <String>['analyze'],
          admin,
        ],
      ]);
      expect(
        memberPubAdd(),
        containsAll(<String>[
          'ui@{path: ../../packages/ui}',
          'telemetry@{path: ../../packages/telemetry}',
          'database@{path: ../../packages/database}',
          'api_client@{path: ../../packages/api_client}',
        ]),
      );
      expect(read('apps/admin/lib/main.dart'), contains("import 'package:shop_admin/"));
      expect(
        read('apps/admin/lib/_core/telemetry/telemetry_setup_io.dart'),
        contains("import 'package:telemetry/telemetry.dart';"),
      );
      expect(exists('apps/admin/lib/_core/api_client'), isFalse);
      expect(exists('apps/admin/test/_core/telemetry/error_hub_test.dart'), isFalse);
      expect(runs.last.notes, isEmpty);
      // The shared packages are the user's now: the add leaves them alone.
      expect(read('packages/telemetry/pubspec.yaml'), 'name: telemetry\n');
      expect(
        step(runs.last, CreationStepKind.skeleton).output,
        contains('✎ apps/admin/lib/main.dart'),
      );
      final pubspec = read('apps/admin/pubspec.yaml');
      expect(pubspec, contains('environment:\n  sdk: ^3.14.0\n\nresolution: workspace\n'));
      expect(pubspec, contains('\nflutter:\n  generate: true\n\n'));
      expect(read('apps/admin/analysis_options.yaml'), 'include: ../../analysis_options.yaml\n');
      expect(read('pubspec.lock'), 'lock after\n');
    });

    test('an added app may open outgoing connections on macOS', () async {
      script = withPlatformFiles(resolving);
      final runs = await build().addMember(member(gitRepo: false)).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      for (final name in <String>['DebugProfile', 'Release']) {
        expect(
          read('apps/admin/macos/Runner/$name.entitlements'),
          contains(_networkClient),
          reason: name,
        );
      }
    });

    test('an added app gets the crash reporter of crash_reporter.yaml', () async {
      monorepoOnDisk(reporter: CrashReporter.crashlytics);
      final runs = await build().addMember(member(gitRepo: false)).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(
        commands(),
        anyElement(
          equals(<Object?>[_flutter, memberPubAdd(CrashReporter.crashlytics), file('apps/admin')]),
        ),
      );
      expect(
        memberPubAdd(CrashReporter.crashlytics),
        containsAll(<String>['firebase_core', 'firebase_crashlytics']),
      );
      // Sentry, for the platforms without Crashlytics, is the telemetry package's.
      expect(memberPubAdd(CrashReporter.crashlytics), isNot(contains('sentry')));
      for (final MapEntry(key: from, value: to) in crashReporterTemplateFiles(
        CrashReporter.crashlytics,
      ).entries) {
        expect(
          read('apps/admin/$to'),
          appPackageFile(
            fillProjectTemplate(
              File('$projectTemplateRoot$from').readAsStringSync(),
              package: 'shop_admin',
              date: DateTime(2026, 11, 6),
            ),
            package: 'shop_admin',
          ),
          reason: to,
        );
      }
      expect(runs.last.notes, <CreationNote>[CreationNote.flutterfireConfigure]);
    });

    for (final (what, prepare, line) in <(String, void Function(), String)>[
      (
        'without packages/telemetry',
        () => Directory(file('packages/telemetry')).deleteSync(recursive: true),
        'The project has no packages/telemetry, packages/database and packages/api_client',
      ),
      (
        'without crash_reporter.yaml',
        () => File(file(crashReporterConfigPath)).deleteSync(),
        '$crashReporterConfigPath names no crash reporter',
      ),
      (
        'with an unknown reporter in crash_reporter.yaml',
        () => File(file(crashReporterConfigPath)).writeAsStringSync('reporter: bugsnag\n'),
        '$crashReporterConfigPath names no crash reporter',
      ),
    ]) {
      test('an app with the skeleton $what fails before flutter create', () async {
        prepare();
        final runs = await build().addMember(member()).toList();

        final create = step(runs.last, CreationStepKind.memberCreate);
        expect(create.status, CreationStepStatus.failed);
        expect(create.output.last, line);
        expect(started, isEmpty);
        expect(exists('apps/admin'), isFalse);
      });
    }

    test('an added app with Firebase Analytics in analytics.yaml notes flutterfire', () async {
      monorepoOnDisk(analytics: AnalyticsService.firebase);
      final runs = await build().addMember(member(gitRepo: false)).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      // The package is there: nothing is written into it and no pub add runs in it.
      expect(read('packages/analytics/pubspec.yaml'), 'name: analytics\n');
      expect(commands().map((command) => command[2]), isNot(contains(file('packages/analytics'))));
      expect(runs.last.notes, <CreationNote>[CreationNote.flutterfireConfigure]);
    });

    test('an add into a monorepo without packages/analytics writes it, log only', () async {
      // A monorepo made before packages/analytics.
      Directory(file('packages/analytics')).deleteSync(recursive: true);
      final runs = await build().addMember(member()).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      for (final to in analyticsPackageFiles(AnalyticsService.logOnly).values) {
        expect(exists(to), isTrue, reason: to);
      }
      expect(read(analyticsConfigPath), analyticsConfig(AnalyticsService.logOnly));
      expect(
        commands(),
        anyElement(
          equals(<Object?>[
            _flutter,
            <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.logOnly)],
            file('packages/analytics'),
          ]),
        ),
      );
      // The package goes into the add's commit with the member.
      expect(
        commands().where((command) => (command[1]! as List<String>).first == 'commit').single[1],
        containsAllInOrder(<String>['--', 'apps/admin', 'packages/analytics']),
      );
      expect(runs.last.notes, isEmpty);
    });

    test('a rolled back add removes the packages/analytics it wrote', () async {
      // A monorepo made before packages/analytics.
      Directory(file('packages/analytics')).deleteSync(recursive: true);
      script = (process) {
        if (!process.arguments.contains('build_runner')) return resolving(process);
        Timer.run(() => process.exit(1));
      };
      final runs = await build().addMember(member()).toList();

      expect(step(runs.last, CreationStepKind.skeleton).status, CreationStepStatus.failed);
      expect(exists('apps/admin'), isFalse);
      expect(exists('packages/analytics'), isFalse);
    });

    test('an empty app needs no shared packages', () async {
      Directory(file('packages/telemetry')).deleteSync(recursive: true);
      final runs = await build()
          .addMember(member(template: NewProjectTemplate.plain, gitRepo: false))
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
    });

    test('without build_runner in the root it builds the member alone', () async {
      monorepoOnDisk(buildRunner: false);
      await build().addMember(member(gitRepo: false)).toList();

      expect(
        commands(),
        anyElement(
          equals(<Object?>[
            dart(),
            <String>['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
            file('apps/admin'),
          ]),
        ),
      );
      expect(read('pubspec.yaml'), isNot(contains('build_runner')));
    });

    test('add dart package', () async {
      // The root's constraint wins over the Dart of the SDK.
      dartVersion = '3.15.2';
      final runs = await build()
          .addMember(member(kind: MemberKind.dartPackage, folder: 'core', gitRepo: false))
          .toList();

      expect(runs.last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.memberCreate,
        CreationStepKind.pubGet,
        CreationStepKind.analyze,
      ]);
      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      final core = file('packages/core');
      expect(commands(), <List<Object?>>[
        <Object?>[
          dart(),
          <String>['create', '-t', 'package', '--no-pub', core],
          root(),
        ],
        <Object?>[
          _flutter,
          <String>['pub', 'get'],
          root(),
        ],
        <Object?>[
          _flutter,
          <String>['analyze'],
          core,
        ],
      ]);
      final pubspec = read('packages/core/pubspec.yaml');
      expect(pubspec, startsWith('name: shop_core\n'));
      expect(pubspec, contains('sdk: ^3.14.0\n\nresolution: workspace\n'));
    });

    test('a Dart app is renamed and its imports follow', () async {
      await build()
          .addMember(member(kind: MemberKind.dartApp, folder: 'server', gitRepo: false))
          .toList();

      final server = file('apps/server');
      expect(started.first.arguments, <String>['create', '-t', 'console', '--no-pub', server]);
      expect(started.first.workingDirectory, root());
      expect(read('apps/server/pubspec.yaml'), startsWith('name: shop_server\n'));
      expect(read('apps/server/bin/server.dart'), "import 'package:shop_server/server.dart';\n");
      expect(read('apps/server/.dart_tool/x.dart'), contains('package:server/'));
      expect(read('apps/server/analysis_options.yaml'), 'include: ../../analysis_options.yaml\n');
    });

    // The member inherits the root's `avoid_print`: the `print` of the samples `dart create`
    // writes failed the add's `flutter analyze`.
    test('the samples of a Dart member write to stdout instead of print', () async {
      script = (process) {
        if (process.executable == dart() && process.arguments.first == 'create') {
          final dir = process.arguments.last;
          final name = p.basename(dir);
          Directory(p.join(dir, 'example')).createSync(recursive: true);
          Directory(p.join(dir, 'lib')).createSync(recursive: true);
          File(p.join(dir, 'example', '${name}_example.dart')).writeAsStringSync(
            "import 'package:$name/$name.dart';\n\nvoid main() {\n  print('awesome');\n}\n",
          );
          File(p.join(dir, 'lib', '$name.dart')).writeAsStringSync("// print('x');\n");
        }
        resolving(process);
      };

      await build()
          .addMember(member(kind: MemberKind.dartApp, folder: 'server', gitRepo: false))
          .toList();
      await build()
          .addMember(member(kind: MemberKind.dartPackage, folder: 'core', gitRepo: false))
          .toList();

      expect(
        read('apps/server/example/server_example.dart'),
        "import 'dart:io';\n\nimport 'package:shop_server/server.dart';\n\n"
        "void main() {\n  stdout.writeln('awesome');\n}\n",
      );
      expect(
        read('packages/core/example/core_example.dart'),
        contains("stdout.writeln('awesome')"),
      );
      // Only the samples a member runs are touched, and a file without `print` stays as it was.
      expect(read('apps/server/lib/server.dart'), "// print('x');\n");
      expect(read('apps/server/bin/server.dart'), "import 'package:shop_server/server.dart';\n");
    });

    test('commit stages only the member', () async {
      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.done);
      expect(
        started.where((process) => process.executable == git()).map((process) => process.arguments),
        <List<String>>[
          <String>['check-ignore', '-q', 'pubspec.lock'],
          <String>['add', 'apps/admin', 'pubspec.lock'],
          // The pathspec keeps what the user had staged out of the commit.
          <String>['commit', '-m', 'Add Flutter app admin', '--', 'apps/admin', 'pubspec.lock'],
        ],
      );
    });

    test('a file staged before the add stays staged and out of the commit', () async {
      realGit();
      File(file('notes.txt')).writeAsStringSync('mine\n');
      gitIn(<String>['add', 'notes.txt']);

      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.done);
      final committed = lastCommit();
      expect(committed.first, 'Add Flutter app admin');
      expect(committed, containsAll(<String>['apps/admin/pubspec.yaml', 'pubspec.lock']));
      expect(committed, isNot(contains('notes.txt')));
      expect(gitIn(<String>['diff', '--cached', '--name-only']), 'notes.txt\n');
    }, skip: noGit);

    test('a repository that ignores pubspec.lock gets the member alone', () async {
      File(file('pubspec.lock')).deleteSync();
      File(file('.gitignore')).writeAsStringSync('pubspec.lock\n');
      realGit();

      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      final committed = lastCommit();
      expect(committed.first, 'Add Flutter app admin');
      expect(committed, contains('apps/admin/pubspec.yaml'));
      expect(committed, isNot(contains('pubspec.lock')));
      expect(gitIn(<String>['status', '--porcelain']), isEmpty);
      expect(read('pubspec.lock'), 'lock after\n');
    }, skip: noGit);

    test('a tracked pubspec.lock is committed even when .gitignore lists it', () async {
      realGit();
      File(file('.gitignore')).writeAsStringSync('pubspec.lock\n');
      gitIn(<String>['add', '.gitignore']);
      gitIn(<String>['commit', '-q', '-m', 'Ignore the lock']);

      await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(lastCommit(), containsAll(<String>['apps/admin/pubspec.yaml', 'pubspec.lock']));
    }, skip: noGit);

    test('stop rolls back', () async {
      script = (process) {
        if (isCreate(process)) {
          // Half made: the folder is there, the command never ends.
          Directory(process.arguments.last).createSync(recursive: true);
          File(p.join(process.arguments.last, 'pubspec.yaml')).writeAsStringSync(_createdPubspec);
          return;
        }
        resolving(process);
      };
      final repository = build();
      final runs = <CreationRun>[];
      final done = repository.addMember(member()).listen(runs.add).asFuture<void>();
      await until(() => started.isNotEmpty);

      await repository.stop();
      await done;

      final create = step(runs.last, CreationStepKind.memberCreate);
      expect(create.status, CreationStepStatus.failed);
      expect(create.output, containsAllInOrder(<String>['Stopped', 'Removed apps/admin']));
      expect(create.output.last, 'Removed apps/admin');
      expect(exists('apps/admin'), isFalse);
      expect(read('pubspec.lock'), lockBefore);
      expect(started, hasLength(1));
    });

    test('a failed step before commit rolls back', () async {
      script = (process) {
        if (!isPub(process)) return resolving(process);
        File(file('pubspec.lock')).writeAsStringSync('half resolved\n');
        Timer.run(() {
          process
            ..emitError('Because shop_admin depends on nothing that exists...')
            ..exit(1);
        });
      };
      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      final pubGet = step(runs.last, CreationStepKind.pubGet);
      expect(pubGet.status, CreationStepStatus.failed);
      expect(pubGet.output, <String>[
        'Because shop_admin depends on nothing that exists...',
        'Removed apps/admin',
      ]);
      expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.pending);
      expect(exists('apps/admin'), isFalse);
      expect(exists('apps'), isTrue);
      expect(exists('packages/ui/pubspec.yaml'), isTrue);
      expect(read('pubspec.lock'), lockBefore);
      expect(started.map((process) => process.executable), isNot(contains(git())));
    });

    test('rollback deletes a lock that was not there before', () async {
      File(file('pubspec.lock')).deleteSync();
      script = (process) {
        if (!isPub(process)) return resolving(process);
        File(file('pubspec.lock')).writeAsStringSync('half resolved\n');
        Timer.run(() => process.exit(1));
      };
      await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(exists('apps/admin'), isFalse);
      expect(exists('pubspec.lock'), isFalse);
    });

    test('a failed commit rolls back', () async {
      script = (process) {
        if (process.executable != git() || process.arguments.first != 'commit') {
          return resolving(process);
        }
        Timer.run(() {
          process
            ..emitError('Author identity unknown')
            ..exit(128);
        });
      };
      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.failed);
      expect(step(runs.last, CreationStepKind.commit).output.last, 'Removed apps/admin');
      expect(exists('apps/admin'), isFalse);
      expect(read('pubspec.lock'), lockBefore);
      // What the add staged leaves the index again; nothing else is reset.
      expect(
        started
            .where((process) => process.executable == git())
            .map((process) => <Object?>[process.arguments, process.workingDirectory]),
        <List<Object?>>[
          <Object?>[
            <String>['check-ignore', '-q', 'pubspec.lock'],
            root(),
          ],
          <Object?>[
            <String>['add', 'apps/admin', 'pubspec.lock'],
            root(),
          ],
          <Object?>[
            <String>['commit', '-m', 'Add Flutter app admin', '--', 'apps/admin', 'pubspec.lock'],
            root(),
          ],
          <Object?>[
            <String>['reset', '-q', '--', 'apps/admin', 'pubspec.lock'],
            root(),
          ],
        ],
      );
    });

    test('a git reset that hangs is killed and the rollback goes on', () async {
      script = (process) {
        if (process.executable != git()) return resolving(process);
        switch (process.arguments.first) {
          case 'commit':
            Timer.run(() => process.exit(128));
          case 'reset':
            // Never exits on its own.
            break;
          default:
            resolving(process);
        }
      };
      final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      final reset = started.singleWhere((process) => process.arguments.first == 'reset');
      expect(reset.stopped, isTrue);
      expect(step(runs.last, CreationStepKind.commit).output.last, 'Removed apps/admin');
      expect(exists('apps/admin'), isFalse);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('a failed commit with an ignored lock unstages the member alone', () async {
      lockIgnored = true;
      script = (process) {
        if (process.executable != git() || process.arguments.first != 'commit') {
          return resolving(process);
        }
        Timer.run(() => process.exit(1));
      };
      await build().addMember(member(template: NewProjectTemplate.plain)).toList();

      expect(exists('apps/admin'), isFalse);
      expect(read('pubspec.lock'), lockBefore);
      expect(
        started.where((process) => process.executable == git()).map((process) => process.arguments),
        <List<String>>[
          <String>['check-ignore', '-q', 'pubspec.lock'],
          <String>['add', 'apps/admin'],
          <String>['commit', '-m', 'Add Flutter app admin', '--', 'apps/admin'],
          <String>['reset', '-q', '--', 'apps/admin'],
        ],
      );
    });

    for (final ending in <String>['stop', 'dispose']) {
      test('$ending right after a successful commit keeps the member', () async {
        ScriptedDaemonProcess? commit;
        script = (process) {
          if (process.executable != git() || process.arguments.first != 'commit') {
            return resolving(process);
          }
          commit = process;
          // Exited with 0, the pipes still draining: the step is not marked done yet.
          Timer.run(() => process.exit(0, closePipes: false));
        };
        final repository = build();
        final runs = <CreationRun>[];
        final done = repository
            .addMember(member(template: NewProjectTemplate.plain))
            .listen(runs.add)
            .asFuture<void>();
        await until(() => commit != null);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.running);

        if (ending == 'stop') {
          await repository.stop();
        } else {
          final disposed = repository.dispose();
          await Future<void>.delayed(Duration.zero);
          commit!.closePipes();
          await disposed;
        }
        commit!.closePipes();
        await done;

        expect(exists('apps/admin/pubspec.yaml'), isTrue);
        expect(read('pubspec.lock'), 'lock after\n');
        expect(started.map((process) => process.arguments.first), isNot(contains('reset')));
        expect(
          runs.last.steps.expand((step) => step.output),
          isNot(contains('Removed apps/admin')),
        );
      });
    }

    test('a failed analyze does not roll back', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return resolving(process);
        Timer.run(() {
          process
            ..emitLine('info • deprecated_member_use')
            ..exit(1);
        });
      };
      final runs = await build().addMember(member()).toList();

      final analyze = step(runs.last, CreationStepKind.analyze);
      expect(analyze.status, CreationStepStatus.failed);
      expect(analyze.output, <String>['info • deprecated_member_use']);
      expect(step(runs.last, CreationStepKind.commit).status, CreationStepStatus.done);
      expect(started.map((process) => process.arguments.take(2).join(' ')), contains('commit -m'));
      expect(exists('apps/admin/pubspec.yaml'), isTrue);
      expect(read('pubspec.lock'), 'lock after\n');
    });

    test('without git a failed analyze does not roll back either', () async {
      script = (process) {
        if (process.arguments.first != 'analyze') return resolving(process);
        Timer.run(() => process.exit(1));
      };
      await build().addMember(member(template: NewProjectTemplate.plain, gitRepo: false)).toList();

      expect(exists('apps/admin/pubspec.yaml'), isTrue);
      expect(read('pubspec.lock'), 'lock after\n');
    });

    test('dispose during add rolls back', () async {
      script = (process) {
        if (!isPub(process)) return resolving(process);
        File(file('pubspec.lock')).writeAsStringSync('half resolved\n');
      };
      final repository = build();
      final runs = <CreationRun>[];
      final done = repository
          .addMember(member(template: NewProjectTemplate.plain))
          .listen(runs.add)
          .asFuture<void>();
      await until(() => started.any(isPub));
      final before = runs.length;

      await repository.dispose();

      expect(started.last.stopped, isTrue);
      expect(exists('apps/admin'), isFalse);
      expect(read('pubspec.lock'), lockBefore);
      await done;
      expect(runs, hasLength(before));
    });

    test('an existing folder fails the add and is left alone', () async {
      Directory(file('apps/admin')).createSync(recursive: true);
      File(file('apps/admin/keep.txt')).writeAsStringSync('mine');
      final runs = await build().addMember(member()).toList();

      final create = step(runs.last, CreationStepKind.memberCreate);
      expect(create.status, CreationStepStatus.failed);
      expect(create.output, <String>['The folder already exists']);
      expect(started, isEmpty);
      expect(read('apps/admin/keep.txt'), 'mine');
      expect(read('pubspec.lock'), lockBefore);
    });
  });

  group('members', () {
    late String project;
    void write(String relative, String text) {
      final target = File(p.joinAll(<String>[project, ...relative.split('/')]));
      target.parent.createSync(recursive: true);
      target.writeAsStringSync(text);
    }

    setUp(() {
      project = p.join(parent.path, 'shop');
      write('pubspec.yaml', monorepoRootPubspec(name: 'shop', sdkConstraint: '^3.14.0'));
      write('packages/core/pubspec.yaml', 'name: shop_core\n');
      write('apps/app/pubspec.yaml', 'name: shop_app\n');
    });

    test('checkMember', () async {
      final repository = build();
      expect(
        await repository.checkMember(project, MemberKind.flutterApp, 'app', 'shop_new'),
        MemberProblem.folderExists,
      );
      Directory(p.join(project, 'apps', 'empty')).createSync();
      expect(
        await repository.checkMember(project, MemberKind.dartApp, 'empty', 'shop_new'),
        MemberProblem.folderExists,
      );
      expect(
        await repository.checkMember(project, MemberKind.dartPackage, 'core2', 'shop_core'),
        MemberProblem.packageTaken,
      );
      expect(
        await repository.checkMember(project, MemberKind.dartPackage, 'root', 'shop_workspace'),
        MemberProblem.packageTaken,
      );
      // `apps/core` is free: `core` is taken under `packages/` only.
      expect(
        await repository.checkMember(project, MemberKind.flutterApp, 'core', 'shop_desk'),
        isNull,
      );
    });

    test('suggestedPackageName', () async {
      final repository = build();
      expect(await repository.suggestedPackageName(project, 'admin'), 'shop_admin');

      final cafe = p.join(parent.path, 'cafe_pos');
      Directory(cafe).createSync();
      File(p.join(cafe, 'pubspec.yaml')).writeAsStringSync('name: cafe_pos_workspace\n');
      expect(await repository.suggestedPackageName(cafe, 'admin'), 'cafe_pos_admin');

      final tools = p.join(parent.path, 'tools');
      Directory(tools).createSync();
      File(p.join(tools, 'pubspec.yaml')).writeAsStringSync('name: tools\n');
      expect(await repository.suggestedPackageName(tools, 'admin'), 'tools_admin');
    });

    test('hasUiPackage', () async {
      final repository = build();
      expect(await repository.hasUiPackage(project), isFalse);
      write('packages/ui/pubspec.yaml', 'name: ui\n');
      expect(await repository.hasUiPackage(project), isTrue);
    });

    test('hasSharedPackages', () async {
      final repository = build();
      expect(await repository.hasSharedPackages(project), isFalse);
      write('packages/database/pubspec.yaml', 'name: database\n');
      write('packages/api_client/pubspec.yaml', 'name: api_client\n');
      expect(await repository.hasSharedPackages(project), isFalse, reason: 'no packages/telemetry');
      write('packages/telemetry/pubspec.yaml', 'name: telemetry\n');
      expect(await repository.hasSharedPackages(project), isTrue);
    });

    test('uiUsesSdkMaterial', () async {
      final repository = build();
      expect(await repository.uiUsesSdkMaterial(project), isFalse);
      write('packages/ui/pubspec.yaml', 'name: ui\n');
      write(
        'packages/ui/lib/ui.dart',
        "library;\n\nexport 'package:material_ui/material_ui.dart';\n",
      );
      write('packages/ui/lib/src/a.dart', "import 'package:flutter/widgets.dart';\n");
      expect(await repository.uiUsesSdkMaterial(project), isFalse);

      write('packages/ui/lib/ui.dart', "library;\n\nexport 'package:flutter/material.dart';\n");
      expect(await repository.uiUsesSdkMaterial(project), isTrue);

      write(
        'packages/ui/lib/ui.dart',
        "library;\n\nexport 'package:material_ui/material_ui.dart';\n",
      );
      write('packages/ui/lib/src/a.dart', "import 'package:flutter/cupertino.dart';\n");
      expect(await repository.uiUsesSdkMaterial(project), isTrue);
    });

    test('isGitRepo', () async {
      final repository = build();
      expect(await repository.isGitRepo(project), isFalse);
      Directory(p.join(project, '.git')).createSync();
      expect(await repository.isGitRepo(project), isTrue);
    });

    test('scriptsListingMembers: a cafe_pos-like test.bash', () async {
      write(
        'scripts/test.bash',
        '#!/usr/bin/env bash\nset -euo pipefail\n(cd packages/core && dart test "\$@")\n',
      );
      // Mentions no folder of an existing member.
      write('scripts/analyze.bash', 'flutter analyze packages/core_utils apps/*\n');
      expect(await build().scriptsListingMembers(project), <String>['scripts/test.bash']);
    });

    test("scriptsListingMembers: the monorepo template's scripts", () async {
      for (final relative in monorepoTemplateFiles) {
        write(relative, File('$monorepoTemplateRoot$relative').readAsStringSync());
      }
      write('packages/ui/pubspec.yaml', 'name: ui\n');
      expect(await build().scriptsListingMembers(project), isEmpty);
    });

    test('scriptsListingMembers without scripts/', () async {
      expect(await build().scriptsListingMembers(project), isEmpty);
    });
  });

  group('material_ui', () {
    String dart() => p.join(p.dirname(_flutter), 'dart');

    /// The processes started, as `[executable, arguments, workingDirectory]`.
    List<List<Object?>> commands() => <List<Object?>>[
      for (final process in started)
        <Object?>[process.executable, process.arguments, process.workingDirectory],
    ];

    /// The Dart files of [files] written under [to], keyed by their template path.
    Map<String, String> written(String to, List<String> files) => <String, String>{
      for (final relative in files.where((relative) => relative.endsWith('.dart')))
        relative: File(p.joinAll(<String>[to, ...relative.split('/')])).readAsStringSync(),
    };

    /// The template's Dart files of [files], filled for [package]: copied as they are, or, as the
    /// files of an [app], importing the shared packages.
    Map<String, String> expected(List<String> files, String package, {bool app = false}) =>
        <String, String>{
          for (final relative in files.where((relative) => relative.endsWith('.dart')))
            relative: () {
              final filled = fillProjectTemplate(
                File('$projectTemplateRoot$relative').readAsStringSync(),
                package: package,
                date: DateTime(2026, 11, 6),
              );
              return app ? appPackageFile(filled, package: package) : filled;
            }(),
        };

    /// The commands of a one-app architecture project without git.
    List<List<Object?>> oneApp() => <List<Object?>>[
      <Object?>[
        _flutter,
        <String>[
          'create',
          '--template',
          'app',
          '--org',
          'com.example',
          '--project-name',
          'avera_booking',
          '--platforms',
          'ios,android,macos',
          '--no-pub',
          path(),
        ],
        parent.path,
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', ...skeletonPubAddArguments],
        path(),
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', 'material_ui'],
        p.join(path(), 'packages', 'ui'),
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.logOnly)],
        p.join(path(), 'packages', 'analytics'),
      ],
      for (final name in sharedPackages)
        <Object?>[
          _flutter,
          <String>['pub', 'add', ...sharedPackagePubAddArguments(name)],
          p.join(path(), 'packages', name),
        ],
      <Object?>[
        _flutter,
        <String>['pub', 'get'],
        path(),
      ],
      <Object?>[
        dart(),
        <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
        path(),
      ],
      <Object?>[
        dart(),
        <String>['fix', '--apply', '--code=directives_ordering'],
        path(),
      ],
      <Object?>[
        dart(),
        <String>['format', '.'],
        path(),
      ],
      <Object?>[
        _flutter,
        <String>['analyze'],
        path(),
      ],
    ];

    test('one app installs material_ui in the app and in ui and copies the template', () async {
      final runs = await build().create(request(gitInit: false)).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(commands(), oneApp());
      final files = written(path(), projectTemplateFiles);
      expect(files, expected(projectTemplateFiles, 'avera_booking', app: true));
      for (final entry in files.entries) {
        expect(entry.value, isNot(contains('package:flutter/material.dart')), reason: entry.key);
      }
      expect(
        files['lib/initialization/widget/app.dart'],
        contains("import 'package:material_ui/material_ui.dart';"),
      );
      expect(
        files['packages/ui/lib/ui.dart'],
        contains("export 'package:material_ui/material_ui.dart';"),
      );
    });

    String shop() => p.join(parent.path, 'shop');

    List<List<Object?>> monorepoCommands() => <List<Object?>>[
      <Object?>[
        _flutter,
        <String>[
          'pub',
          'add',
          ...skeletonPubAddArgumentsFor(
            uiPath: '../../packages/ui',
            analyticsPath: '../../packages/analytics',
            sharedPackagesPath: '../../packages',
          ),
        ],
        p.join(shop(), 'apps', 'app'),
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', 'material_ui'],
        p.join(shop(), 'packages', 'ui'),
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', ...analyticsPubAddArguments(AnalyticsService.logOnly)],
        p.join(shop(), 'packages', 'analytics'),
      ],
      for (final name in sharedPackages)
        <Object?>[
          _flutter,
          <String>['pub', 'add', ...sharedPackagePubAddArguments(name)],
          p.join(shop(), 'packages', name),
        ],
      <Object?>[
        _flutter,
        <String>['pub', 'add', 'dev:build_runner'],
        shop(),
      ],
      <Object?>[
        _flutter,
        <String>['pub', 'get'],
        shop(),
      ],
      <Object?>[
        dart(),
        <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
        shop(),
      ],
      <Object?>[
        dart(),
        <String>['fix', '--apply', '--code=directives_ordering'],
        shop(),
      ],
      <Object?>[
        dart(),
        <String>['format', '.'],
        shop(),
      ],
      <Object?>[
        _flutter,
        <String>['analyze'],
        shop(),
      ],
    ];

    test('a monorepo installs material_ui in the app and in ui', () async {
      final runs = await build().create(monorepo()).toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      expect(commands().skip(1), monorepoCommands());
      expect(
        written(p.join(shop(), 'apps', 'app'), projectTemplateAppFiles),
        expected(projectTemplateAppFiles, 'shop_app', app: true),
      );
      expect(written(shop(), projectTemplateUiFiles), expected(projectTemplateUiFiles, 'shop'));
    });

    for (final version in const <String?>['3.47.2', null]) {
      test('one app on Flutter ${version ?? 'unknown'} fails before flutter create', () async {
        flutterVersion = version;
        final runs = await build().create(request(gitInit: false)).toList();

        final create = step(runs.last, CreationStepKind.flutterCreate);
        expect(create.status, CreationStepStatus.failed);
        expect(
          create.output.last,
          'Flutter 3.50 or newer is needed for the feature-first architecture',
        );
        expect(started, isEmpty);
        expect(Directory(path()).existsSync(), isFalse);
      });
    }

    test('a monorepo on Flutter 3.47 fails before it writes the workspace', () async {
      flutterVersion = '3.47.2';
      final runs = await build().create(monorepo()).toList();

      final workspace = step(runs.last, CreationStepKind.workspace);
      expect(workspace.status, CreationStepStatus.failed);
      expect(
        workspace.output.last,
        'Flutter 3.50 or newer is needed for the feature-first architecture',
      );
      expect(started, isEmpty);
      expect(Directory(shop()).existsSync(), isFalse);
    });

    test('a plain project on Flutter 3.47 is not held back', () async {
      flutterVersion = '3.47.2';
      final runs = await build()
          .create(request(template: NewProjectTemplate.plain, gitInit: false))
          .toList();

      expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
    });

    group('add member', () {
      String admin() => p.join(shop(), 'apps', 'admin');

      setUp(() {
        Directory(p.join(shop(), 'packages', 'ui')).createSync(recursive: true);
        File(p.join(shop(), 'pubspec.yaml')).writeAsStringSync(
          '${monorepoRootPubspec(name: 'shop', sdkConstraint: '^3.14.0')}'
          '\ndev_dependencies:\n  build_runner: ^2.11.0\n',
        );
        File(p.join(shop(), 'packages', 'ui', 'pubspec.yaml')).writeAsStringSync('name: ui\n');
        for (final name in sharedPackages) {
          Directory(p.join(shop(), 'packages', name)).createSync(recursive: true);
          File(p.join(shop(), 'packages', name, 'pubspec.yaml')).writeAsStringSync('name: $name\n');
        }
        File(p.join(shop(), crashReporterConfigPath))
            .writeAsStringSync(crashReporterConfig(CrashReporter.sentry));
        Directory(p.join(shop(), 'packages', 'analytics')).createSync(recursive: true);
        File(p.join(shop(), 'packages', 'analytics', 'pubspec.yaml'))
            .writeAsStringSync('name: analytics\n');
      });

      NewMemberRequest member({NewProjectTemplate template = NewProjectTemplate.architecture}) =>
          NewMemberRequest(
            projectId: 1,
            projectPath: shop(),
            kind: MemberKind.flutterApp,
            folder: 'admin',
            packageName: 'shop_admin',
            org: 'com.example',
            platforms: const <FlutterPlatform>{FlutterPlatform.macos},
            template: template,
            gitRepo: false,
          );

      /// The commands after `flutter create`; the user's `packages/ui` is never touched.
      List<List<Object?>> memberCommands() => <List<Object?>>[
        <Object?>[
          _flutter,
          <String>[
            'pub',
            'add',
            ...skeletonPubAddArgumentsFor(
              uiPath: '../../packages/ui',
              analyticsPath: '../../packages/analytics',
              sharedPackagesPath: '../../packages',
            ),
          ],
          admin(),
        ],
        <Object?>[
          _flutter,
          <String>['pub', 'get'],
          shop(),
        ],
        <Object?>[
          dart(),
          <String>['run', 'build_runner', 'build', '--workspace', '--delete-conflicting-outputs'],
          shop(),
        ],
        <Object?>[
          dart(),
          <String>['fix', '--apply', '--code=directives_ordering'],
          admin(),
        ],
        <Object?>[
          dart(),
          <String>['format', '.'],
          admin(),
        ],
        <Object?>[
          _flutter,
          <String>['analyze'],
          admin(),
        ],
      ];

      test('an added app gets material_ui and leaves packages/ui alone', () async {
        final runs = await build().addMember(member()).toList();

        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
        expect(commands().skip(1), memberCommands());
        expect(
          written(admin(), projectTemplateAppFiles),
          expected(projectTemplateAppFiles, 'shop_admin', app: true),
        );
        expect(
          File(p.join(shop(), 'packages', 'ui', 'pubspec.yaml')).readAsStringSync(),
          'name: ui\n',
        );
      });

      test('an app added on Flutter 3.47 fails before flutter create', () async {
        flutterVersion = '3.47.2';
        final runs = await build().addMember(member()).toList();

        final create = step(runs.last, CreationStepKind.memberCreate);
        expect(create.status, CreationStepStatus.failed);
        expect(
          create.output.last,
          'Flutter 3.50 or newer is needed for the feature-first architecture',
        );
        expect(started, isEmpty);
        expect(Directory(admin()).existsSync(), isFalse);
        expect(Directory(p.join(shop(), 'packages', 'ui')).existsSync(), isTrue);
      });

      test('an empty app added on Flutter 3.47 is not held back', () async {
        flutterVersion = '3.47.2';
        final runs = await build().addMember(member(template: NewProjectTemplate.plain)).toList();

        expect(runs.last.steps.map((step) => step.status), everyElement(CreationStepStatus.done));
      });
    });
  });
}
