@Tags(<String>['flutter'])
library;

import 'dart:io' as io;

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/dart_analysis/generated_files.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/flutter_sdk/data/flutter_sdk_repository_impl.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository_impl.dart';
import 'package:flutter_code_agent/project_creation/data/project_template.dart';
import 'package:flutter_code_agent/project_creation/models/creation_step.dart';
import 'package:flutter_code_agent/project_creation/models/new_member_request.dart';
import 'package:flutter_code_agent/project_creation/models/new_project_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Creates a project from the feature-first architecture template with the real `flutter` (no git) in a
/// temp folder, then runs its `scripts/test.bash` (the app and every package with tests: the copied
/// tests of the telemetry module in `packages/telemetry/` and those of `packages/api_client/`),
/// `scripts/format.bash --check`, the `build_runner` commands of the packages' READMEs, and builds
/// it for the web: the gate for the skeleton in `assets/project_template/architecture/` and the
/// module in `lib/_core/telemetry/` (the creation itself runs `flutter analyze`). Then
/// creates a monorepo (`packages/ui` and the shared `telemetry`, `database` and `api_client`), adds
/// a member of every kind to it and runs `make analyze`, `make test` (the module's tests in
/// `packages/telemetry/test/` included), a macOS and a web build in it: the gate for
/// `assets/project_template/monorepo/` and "Add to project".
/// Last, one app with Crashlytics (no `flutterfire configure`) and one with the log only: the
/// gate for the other crash reporters. Also Liquid Glass in one app and in a monorepo, built for the
/// iOS simulator (needs Xcode).
///
/// Opt-in, needs the network:
/// `FLUTTER_RUN_TEST=1 flutter test --tags flutter test/integration/new_project_test.dart`.
void main() {
  final enabled = io.Platform.environment['FLUTTER_RUN_TEST'] == '1';

  /// A repository on the real `flutter` of the PATH, released when the test ends, and that
  /// `flutter`.
  Future<(ProjectCreationRepositoryImpl, String, ShellEnvironment)> realRepository() async {
    final environment = ShellEnvironment(Map<String, String>.of(io.Platform.environment));
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final sdk = FlutterSdkRepositoryImpl(
      which: environment.which,
      environment: environment.variables,
    );
    final found = await sdk.sdkFor(null);
    final flutter = found.path;
    expect(flutter, isNotNull, reason: 'flutter is not on the PATH');

    final repository = ProjectCreationRepositoryImpl(
      database: database,
      flutter: () async => flutter,
      environment: environment,
      // No built-in rules: the skeleton is what this test checks.
      writeRules: (_, {without = const <String>{}}) async => const <String>[],
      loadAsset: (key) => io.File(key).readAsString(),
      dartVersion: () async => found.dartVersion,
      flutterVersion: () async => found.version,
    );
    addTearDown(repository.dispose);
    return (repository, flutter!, environment);
  }

  /// The steps of [run] with their output, for a failure's reason.
  String report(CreationRun run) => <String>[
    for (final step in run.steps) ...<String>[
      '${step.kind.name}: ${step.status.name}',
      ...step.output.map((line) => '  $line'),
    ],
  ].join('\n');

  /// Expects every step of [run] done, `analyze` included: the skeleton imports `material_ui` and
  /// `cupertino_ui`, so it reports nothing on the Flutter 3.50 or newer it needs.
  void expectFinished(CreationRun run, {String? what}) {
    final reason = '${what == null ? '' : '$what\n'}${report(run)}';
    for (final step in run.steps) {
      expect(step.status, CreationStepStatus.done, reason: '${step.kind.name}\n$reason');
    }
  }

  test(
    'the architecture template creates a project that passes analyze and test',
    () async {
      final (repository, flutter, environment) = await realRepository();
      final root = io.Directory.systemTemp.createTempSync('new_project_test');
      addTearDown(() => root.deleteSync(recursive: true));
      final request = NewProjectRequest(
        name: 'skeleton_probe',
        org: 'com.example',
        parent: root.path,
        platforms: const <FlutterPlatform>{FlutterPlatform.macos, FlutterPlatform.web},
        gitInit: false,
      );

      final runs = await repository.create(request).toList();

      final last = runs.last;
      expect(last.steps.map((step) => step.kind), <CreationStepKind>[
        CreationStepKind.flutterCreate,
        CreationStepKind.skeleton,
        CreationStepKind.analyze,
        CreationStepKind.rules,
      ]);
      expectFinished(last);
      // ignore: avoid_print
      print(report(last));

      final project = p.join(root.path, 'skeleton_probe');
      Future<String> run(String executable, List<String> arguments, {String? inFolder}) async {
        final result = await io.Process.run(
          executable,
          arguments,
          workingDirectory: inFolder ?? project,
          environment: environment.variables,
        );
        expect(
          result.exitCode,
          0,
          reason: '$executable ${arguments.join(' ')}\n${result.stdout}\n${result.stderr}',
        );
        return '${result.stdout}';
      }

      // The tests of the telemetry module came with it, in its package: none in the app.
      final moduleTests = io.Directory(p.join(project, 'packages', 'telemetry', 'test'));
      expect(
        moduleTests.listSync().whereType<io.File>(),
        hasLength(telemetryModuleTestFiles.length),
      );
      expect(io.Directory(p.join(project, 'test', '_core', 'telemetry')).existsSync(), isFalse);
      expect(
        io.File(p.join(project, 'packages', 'api_client', 'test', 'api_client_http_test.dart'))
            .existsSync(),
        isTrue,
      );

      // The project's own script runs the app's tests, then those of every package with a test/.
      final tested = await run('bash', const <String>['scripts/test.bash']);
      expect(tested, isNot(contains('Some tests failed')));
      for (final name in const <String>['telemetry', 'api_client', 'analytics']) {
        final start = tested.indexOf('==> packages/$name/');
        expect(start, isNot(-1), reason: '$name\n$tested');
        final next = tested.indexOf('==> ', start + 1);
        final section = tested.substring(start, next == -1 ? tested.length : next);
        expect(section, contains('All tests passed!'), reason: '$name\n$section');
      }

      // The commands of the packages' READMEs: one package, then the whole workspace.
      await run('dart', const <String>[
        'run',
        'build_runner',
        'build',
        '-d',
      ], inFolder: p.join(project, 'packages', 'database'));
      await run('dart', const <String>['run', 'build_runner', 'build', '--workspace', '-d']);

      // The asset bundle compiles the shader of packages/ui: a wrong path in pubspec.yaml fails
      // here, not in `analyze` or `test`.
      await run(flutter, const <String>['build', 'bundle']);

      // The web build takes the console-only `ErrorUtil`: the module (drift, `dart:io`) stays out.
      await run('make', const <String>['build-web']);

      // A new project is ready for a release: its sample keys are allowed, the source maps are out
      // of build/web, and git holds nothing secret.
      expect(
        io.File(p.join(project, 'build', 'debug-info', 'web', 'main.dart.js.map')).existsSync(),
        isTrue,
      );
      await run('git', const <String>['init', '-q']);
      io.File(p.join(project, '.env')).writeAsStringSync('A=1');
      await run('git', const <String>['add', '-A']);
      await run('git', const <String>[
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.com',
        '-c',
        'commit.gpgsign=false',
        'commit',
        '-q',
        '-m',
        'first',
      ]);
      final checked = await run('make', const <String>['check-release']);
      expect(checked, contains('build/web (built'));
      expect(checked, contains('No secrets found.'));

      // Git holds no generated code, and a clone, which has none, passes what CI runs.
      final tracked = (await run('git', const <String>['ls-files'])).split('\n');
      expect(tracked, contains('packages/database/lib/src/database.dart'));
      expect(tracked.where(isGeneratedDartFile), isEmpty);
      final clone = p.join(root.path, 'clone');
      await run('git', <String>['clone', '-q', project, clone]);
      final ci = await run('make', const <String>['ci'], inFolder: clone);
      expect(ci, contains('All tests passed!'));
      expect(
        io.File(p.join(clone, 'packages', 'database', 'lib', 'src', 'database.g.dart'))
            .existsSync(),
        isTrue,
      );
      expect(await run('git', const <String>['status', '--porcelain'], inFolder: clone), isEmpty);

      // `make analyze` checks the format: a fresh project passes it (nothing above changes a
      // source file).
      await run('bash', const <String>['scripts/format.bash', '--check']);
    },
    skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'a bloc project gets the bloc skeleton, and the examples of bloc.md build and pass',
    () async {
      final (repository, flutter, environment) = await realRepository();
      final root = io.Directory.systemTemp.createTempSync('new_project_bloc_test');
      addTearDown(() => root.deleteSync(recursive: true));
      final request = NewProjectRequest(
        name: 'bloc_probe',
        org: 'com.example',
        parent: root.path,
        platforms: const <FlutterPlatform>{FlutterPlatform.macos},
        gitInit: false,
        stateManagement: StateManagement.bloc,
      );

      final runs = await repository.create(request).toList();
      expectFinished(runs.last);
      final project = p.join(root.path, 'bloc_probe');
      String read(String relative) => io.File(p.join(project, relative)).readAsStringSync();
      expect(read('pubspec.yaml'), allOf(contains('flutter_bloc:'), isNot(contains('control:'))));
      expect(read('lib/initialization/data/initialization.dart'), contains('sequential()'));

      Future<void> run(String executable, List<String> arguments) async {
        final result = await io.Process.run(
          executable,
          arguments,
          workingDirectory: project,
          environment: environment.variables,
        );
        expect(
          result.exitCode,
          0,
          reason: '$executable ${arguments.join(' ')}\n${result.stdout}\n${result.stderr}',
        );
      }

      // The first `dart` block under [heading] of bloc.md.
      final rule = io.File('assets/knowledge/rules/bloc.md').readAsStringSync();
      String block(String heading) {
        final section = rule.substring(rule.indexOf('## $heading\n'));
        final start = section.indexOf('```dart\n') + '```dart\n'.length;
        return section.substring(start, section.indexOf('\n```', start));
      }

      void write(String relative, String text) => io.File(p.join(project, relative))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);

      write('lib/products/data/products_repository.dart', '''
import 'package:bloc_probe/products/models/products_data.dart';

/// Pages of products.
abstract interface class IProductsRepository {
  /// The page [number], from 1.
  Future<ProductsPage> page(int number);
}
''');
      write('lib/products/models/products_data.dart', '''
import 'package:meta/meta.dart';

/// One page of products.
@immutable
final class ProductsPage {
  /// Creates a page.
  const ProductsPage({required this.rows, required this.hasMore});

  /// The products of the page.
  final List<String> rows;

  /// Whether a page follows.
  final bool hasMore;
}

/// The products on screen.
@immutable
final class ProductsData {
  /// Creates the data.
  const ProductsData({required this.rows, required this.nextPage, required this.hasMore});

  /// The data of the first page.
  factory ProductsData.firstPage(ProductsPage page) =>
      ProductsData(rows: page.rows, nextPage: 2, hasMore: page.hasMore);

  /// No products yet.
  static const ProductsData empty = ProductsData(rows: <String>[], nextPage: 1, hasMore: true);

  /// The products loaded so far.
  final List<String> rows;

  /// The page to load next.
  final int nextPage;

  /// Whether a page follows.
  final bool hasMore;

  /// These products and those of [page].
  ProductsData withPage(ProductsPage page) => ProductsData(
    rows: <String>[...rows, ...page.rows],
    nextPage: nextPage + 1,
    hasMore: page.hasMore,
  );
}
''');
      // The rule's imports are package:bloc and freezed_annotation; the model files sort between.
      final bloc = block('One file per bloc').replaceFirst(
        "import 'package:freezed_annotation/freezed_annotation.dart';",
        "import 'package:bloc_probe/products/data/products_repository.dart';\n"
            "import 'package:bloc_probe/products/models/products_data.dart';\n"
            "import 'package:freezed_annotation/freezed_annotation.dart';",
      );
      write('lib/products/bloc/products_bloc.dart', '$bloc\n');
      write('test/products/products_bloc_test.dart', '''
import 'package:bloc_probe/products/bloc/products_bloc.dart';
import 'package:bloc_probe/products/data/products_repository.dart';
import 'package:bloc_probe/products/models/products_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

const ProductsPage page1 = ProductsPage(rows: <String>['tea'], hasMore: false);
final ProductsData someRows = ProductsData.firstPage(
  const ProductsPage(rows: <String>['coffee'], hasMore: true),
);

${block('Testing a bloc')}
''');

      await run(flutter, const <String>['pub', 'add', 'dev:mocktail']);
      await run('dart', const <String>[
        'run',
        'build_runner',
        'build',
        '--delete-conflicting-outputs',
      ]);
      await run(flutter, const <String>['analyze']);
      await run(flutter, const <String>['test']);
    },
    skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
    timeout: const Timeout(Duration(minutes: 15)),
  );

  test(
    'a typed application ID reaches every platform and the macOS and Android builds',
    () async {
      final (repository, flutter, environment) = await realRepository();
      final root = io.Directory.systemTemp.createTempSync('new_project_test');
      addTearDown(() => root.deleteSync(recursive: true));
      final app = p.join(root.path, 'id_probe');
      final request = NewProjectRequest(
        name: 'id_probe',
        org: 'tj.avera',
        applicationId: 'tj.avera.pos_app',
        parent: root.path,
        platforms: FlutterPlatform.values.toSet(),
        template: NewProjectTemplate.plain,
        gitInit: false,
      );

      final last = (await repository.create(request).toList()).last;
      expectFinished(last);
      String read(String relative) => io.File(p.join(app, relative)).readAsStringSync();

      expect(read('android/app/build.gradle.kts'), contains('applicationId = "tj.avera.pos_app"'));
      expect(read('android/app/build.gradle.kts'), contains('namespace = "tj.avera.pos_app"'));
      expect(
        read('android/app/src/main/kotlin/tj/avera/pos_app/MainActivity.kt'),
        startsWith('package tj.avera.pos_app'),
      );
      expect(read('linux/CMakeLists.txt'), contains('APPLICATION_ID "tj.avera.pos_app"'));
      for (final file in const <String>[
        'ios/Runner.xcodeproj/project.pbxproj',
        'macos/Runner.xcodeproj/project.pbxproj',
        'macos/Runner/Configs/AppInfo.xcconfig',
      ]) {
        final text = read(file);
        expect(text, contains('PRODUCT_BUNDLE_IDENTIFIER = tj.avera.posApp'), reason: file);
        expect(text, isNot(contains('idProbe')), reason: file);
      }

      final macos = await io.Process.run(
        flutter,
        const <String>['build', 'macos', '--debug'],
        workingDirectory: app,
        environment: environment.variables,
      );
      expect(macos.exitCode, 0, reason: '${macos.stdout}\n${macos.stderr}');
      final plist = io.File(
        p.join(app, 'build/macos/Build/Products/Debug/id_probe.app/Contents/Info.plist'),
      ).readAsStringSync();
      expect(plist, contains('<string>tj.avera.posApp</string>'));

      final apk = await io.Process.run(
        flutter,
        const <String>['build', 'apk', '--debug'],
        workingDirectory: app,
        environment: environment.variables,
      );
      expect(apk.exitCode, 0, reason: '${apk.stdout}\n${apk.stderr}');
    },
    skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
    timeout: const Timeout(Duration(minutes: 20)),
  );

  for (final (structure, stateManagement) in const <(ProjectStructure, StateManagement)>[
    (ProjectStructure.single, StateManagement.control),
    (ProjectStructure.monorepo, StateManagement.bloc),
  ]) {
    test(
      'Liquid Glass in a ${structure.name} project with ${stateManagement.name} passes analyze and '
      'test and builds for iOS',
      () async {
        final (repository, flutter, environment) = await realRepository();
        final root = io.Directory.systemTemp.createTempSync('glass_${structure.name}_test');
        addTearDown(() => root.deleteSync(recursive: true));
        final request = NewProjectRequest(
          name: 'glass_probe',
          org: 'com.example',
          parent: root.path,
          platforms: const <FlutterPlatform>{FlutterPlatform.ios, FlutterPlatform.macos},
          gitInit: false,
          structure: structure,
          stateManagement: stateManagement,
          liquidGlass: true,
        );

        expectFinished((await repository.create(request).toList()).last, what: structure.name);

        // The example of the rule is real code: with it the app is still clean.
        final rule = io.File(p.join(request.path, 'docs', 'rules', 'liquid-glass.md'))
            .readAsStringSync();
        final page = RegExp(
          r'^```dart\n// glass_page\.dart\n(.*?)^```$',
          multiLine: true,
          dotAll: true,
        ).firstMatch(rule)![1]!;
        io.File(p.join(request.appPath, 'lib', 'home', 'widgets', 'glass_page.dart'))
            .writeAsStringSync(page);
        for (final arguments in const <List<String>>[
          <String>['analyze'],
          <String>['test'],
          <String>['build', 'ios', '--simulator', '--debug'],
        ]) {
          final result = await io.Process.run(
            flutter,
            arguments,
            workingDirectory: request.appPath,
            environment: environment.variables,
          );
          expect(result.exitCode, 0, reason: '$arguments\n${result.stdout}\n${result.stderr}');
        }
      },
      skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
      timeout: const Timeout(Duration(minutes: 20)),
    );
  }

  for (final reporter in const <CrashReporter>[CrashReporter.crashlytics, CrashReporter.logOnly]) {
    test(
      'one app with ${reporter.name} passes analyze and test',
      () async {
        final (repository, flutter, environment) = await realRepository();
        final root = io.Directory.systemTemp.createTempSync('new_project_${reporter.name}_test');
        addTearDown(() => root.deleteSync(recursive: true));
        final request = NewProjectRequest(
          name: 'reporter_probe',
          org: 'com.example',
          parent: root.path,
          platforms: const <FlutterPlatform>{FlutterPlatform.macos},
          gitInit: false,
          crashReporter: reporter,
          // Crashlytics and Firebase Analytics together: two `Firebase.initializeApp()` calls.
          analytics: reporter == CrashReporter.crashlytics
              ? AnalyticsService.firebase
              : AnalyticsService.logOnly,
        );

        final last = (await repository.create(request).toList()).last;
        // The analyze step passed: without `flutterfire configure` too.
        expectFinished(last, what: reporter.name);
        expect(
          last.notes,
          reporter == CrashReporter.crashlytics
              ? <CreationNote>[CreationNote.flutterfireConfigure]
              : isEmpty,
        );

        final project = p.join(root.path, 'reporter_probe');
        final pubspec = io.File(p.join(project, 'pubspec.yaml')).readAsStringSync();
        if (reporter == CrashReporter.crashlytics) {
          expect(pubspec, allOf(contains('firebase_core:'), contains('firebase_crashlytics:')));
          // Sentry stays for the platforms Crashlytics lacks: a dependency of packages/telemetry.
          expect(
            io.File(p.join(project, 'packages', 'telemetry', 'pubspec.yaml')).readAsStringSync(),
            contains('sentry:'),
          );
        } else {
          expect(pubspec, isNot(contains('sentry')));
          expect(pubspec, isNot(contains('firebase')));
          expect(
            io.File(p.join(project, 'packages', 'telemetry', 'pubspec.yaml')).readAsStringSync(),
            isNot(contains('sentry')),
          );
        }
        // packages/analytics is a workspace member with its own packages and tests.
        expect(pubspec, contains('  - packages/analytics\n'));
        final analytics = p.join(project, 'packages', 'analytics');
        final analyticsPubspec = io.File(p.join(analytics, 'pubspec.yaml')).readAsStringSync();
        if (reporter == CrashReporter.crashlytics) {
          expect(analyticsPubspec, contains('firebase_analytics:'));
        } else {
          expect(analyticsPubspec, isNot(contains('firebase')));
        }
        final analyticsTested = await io.Process.run(
          flutter,
          const <String>['test'],
          workingDirectory: analytics,
          environment: environment.variables,
        );
        expect(
          analyticsTested.exitCode,
          0,
          reason: '${analyticsTested.stdout}\n${analyticsTested.stderr}',
        );
        expect(
          analyticsTested.stdout,
          contains(
            reporter == CrashReporter.crashlytics
                ? '+13: All tests passed!'
                : '+6: All tests passed!',
          ),
        );

        // The module's tests are in its package, without the Sentry gateway's for the log only.
        final moduleTests = io.Directory(p.join(project, 'packages', 'telemetry', 'test'));
        expect(
          moduleTests.listSync().whereType<io.File>(),
          hasLength(telemetryModuleTestFilesFor(reporter).length),
          reason: reporter.name,
        );
        final tested = await io.Process.run(
          'bash',
          const <String>['scripts/test.bash'],
          workingDirectory: project,
          environment: environment.variables,
        );
        expect(tested.exitCode, 0, reason: '${tested.stdout}\n${tested.stderr}');
        expect(tested.stdout, contains('==> packages/telemetry/'));
        expect(tested.stdout, isNot(contains('Some tests failed')));
        // Only Crashlytics keeps a telemetry test in the app: that of its reporter.
        expect(
          io.Directory(p.join(project, 'test', '_core', 'telemetry')).existsSync(),
          reporter == CrashReporter.crashlytics,
        );
        if (reporter == CrashReporter.crashlytics) {
          expect(tested.stdout, contains('test/_core/telemetry/'));
          // The reporter's own test: no gateway and one log line while Firebase is not set up.
          final own = await io.Process.run(
            flutter,
            const <String>['test', 'test/_core/telemetry/crash_reporter_test.dart'],
            workingDirectory: project,
            environment: environment.variables,
          );
          expect(own.exitCode, 0, reason: '${own.stdout}\n${own.stderr}');
          expect(own.stdout, contains('+5: All tests passed!'));
        }
      },
      skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
      timeout: const Timeout(Duration(minutes: 15)),
    );
  }

  test(
    'monorepo with every kind of member',
    () async {
      final (repository, flutter, environment) = await realRepository();
      final parent = io.Directory.systemTemp.createTempSync('new_monorepo_test');
      addTearDown(() => parent.deleteSync(recursive: true));
      final request = NewProjectRequest(
        name: 'shop',
        org: 'com.example',
        parent: parent.path,
        platforms: const <FlutterPlatform>{FlutterPlatform.macos, FlutterPlatform.web},
        gitInit: false,
        structure: ProjectStructure.monorepo,
      );

      final created = (await repository.create(request).toList()).last;
      expectFinished(created);
      // The app keeps its glue; the module, the database and the HTTP client are packages.
      for (final name in <String>['ui', ...sharedPackages]) {
        expect(
          io.File(p.join(request.path, 'packages', name, 'pubspec.yaml')).existsSync(),
          isTrue,
          reason: name,
        );
      }
      expect(
        io.Directory(p.join(request.path, 'apps', 'app', 'lib', '_core', 'api_client'))
            .existsSync(),
        isFalse,
      );
      final moduleTests = io.Directory(p.join(request.path, 'packages', 'telemetry', 'test'));
      expect(
        moduleTests.listSync().whereType<io.File>(),
        hasLength(telemetryModuleTestFiles.length),
      );

      for (final (kind, folder) in const <(MemberKind, String)>[
        (MemberKind.flutterApp, 'admin'),
        (MemberKind.dartApp, 'server'),
        (MemberKind.flutterPackage, 'kit'),
        (MemberKind.dartPackage, 'core'),
      ]) {
        final added =
            (await repository
                    .addMember(
                      NewMemberRequest(
                        projectId: 1,
                        projectPath: request.path,
                        kind: kind,
                        folder: folder,
                        packageName: await repository.suggestedPackageName(request.path, folder),
                        org: 'com.example',
                        platforms: const <FlutterPlatform>{FlutterPlatform.macos},
                        template: NewProjectTemplate.architecture,
                        gitRepo: false,
                      ),
                    )
                    .toList())
                .last;
        expectFinished(added, what: '${kind.name} $folder');
      }

      Future<String> run(String executable, List<String> arguments, {String? inFolder}) async {
        final result = await io.Process.run(
          executable,
          arguments,
          workingDirectory: inFolder ?? request.path,
          environment: environment.variables,
        );
        expect(
          result.exitCode,
          0,
          reason: '$executable ${arguments.join(' ')}\n${result.stdout}\n${result.stderr}',
        );
        return '${result.stdout}';
      }

      // The workspace's own scripts find the three packages.
      await run('make', const <String>['analyze']);
      final tested = await run('make', const <String>['test']);
      expect(tested, contains('==> packages/telemetry/'));
      expect(tested, contains('==> apps/admin/'));
      expect(tested, isNot(contains('Some tests failed')));
      // The module's tests ran in their package: the JSON report of scripts/test.bash names each.
      final report = io.File(p.join(request.path, 'packages', 'telemetry', 'reports', 'tests.json'))
          .readAsStringSync();
      for (final file in telemetryModuleTestFiles) {
        expect(report, contains('packages/telemetry/test/$file'), reason: file);
      }
      expect(tested, contains('==> packages/analytics/'));
      expect(
        io.File(p.join(request.path, analyticsConfigPath)).readAsStringSync(),
        analyticsConfig(AnalyticsService.logOnly),
      );
      // The macOS build compiles the shimmer shader the app takes from packages/ui.
      await run(flutter, const <String>[
        'build',
        'macos',
        '--debug',
      ], inFolder: p.join(request.path, 'apps', 'app'));
      // The web build of the app: `packages/telemetry` is reached through the conditional import
      // only, so drift and `dart:io` stay out of it.
      await run('make', const <String>['build-web', 'APP=app']);
      final checked = await run('make', const <String>['check-release', 'APP=app']);
      expect(checked, contains('apps/app/build/web (built'));
      expect(checked, contains('No secrets found.'));
    },
    skip: enabled ? false : 'set FLUTTER_RUN_TEST=1 to run (needs the network)',
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
