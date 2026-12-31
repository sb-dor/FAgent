import 'dart:io';

import 'package:flutter_code_agent/external_editors/data/external_editors_repository.dart';
import 'package:flutter_code_agent/external_editors/models/external_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory sandbox;
  late String system;
  late String home;
  late String project;
  late List<List<String>> runs;
  var exitCode = 0;
  late ExternalEditorsRepositoryImpl repository;

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('external_editors');
    system = p.join(sandbox.path, 'Applications');
    home = p.join(sandbox.path, 'home', 'Applications');
    project = p.join(sandbox.path, 'my shop');
    Directory(project).createSync();
    runs = <List<String>>[];
    exitCode = 0;
    repository = ExternalEditorsRepositoryImpl(
      applicationFolders: <String>[system, home],
      runProcess: (executable, arguments) async {
        runs.add(<String>[executable, ...arguments]);
        return ProcessResult(0, exitCode, '', 'no');
      },
    );
  });
  tearDown(() => sandbox.deleteSync(recursive: true));

  void install(String folder, String bundle) =>
      Directory(p.join(folder, bundle)).createSync(recursive: true);

  test('the installed editors, wherever they are and whatever the edition', () async {
    expect(await repository.installed(), isEmpty);
    install(home, 'IntelliJ IDEA CE.app');
    install(system, 'Visual Studio Code.app');
    expect(await repository.installed(), <ExternalEditor>[
      ExternalEditor.vsCode,
      ExternalEditor.intelliJ,
    ]);
  });

  test('opens the folder of the project with the application found', () async {
    install(home, 'Cursor.app');
    await repository.open(ExternalEditor.cursor, project);
    expect(runs, <List<String>>[
      <String>['open', '-a', p.join(home, 'Cursor.app'), project],
    ]);
  });

  test('Xcode opens the native part, and is for projects that have one', () async {
    install(system, 'Xcode.app');
    expect(repository.canOpen(ExternalEditor.xcode, project), isFalse);
    expect(repository.canOpen(ExternalEditor.zed, project), isTrue);

    final macos = p.join(project, 'macos', 'Runner.xcworkspace');
    Directory(macos).createSync(recursive: true);
    expect(repository.canOpen(ExternalEditor.xcode, project), isTrue);
    await repository.open(ExternalEditor.xcode, project);
    expect(runs.single.last, macos);

    final ios = p.join(project, 'ios', 'Runner.xcworkspace');
    Directory(ios).createSync(recursive: true);
    await repository.open(ExternalEditor.xcode, project);
    expect(runs.last.last, ios);
  });

  test('says what went wrong', () async {
    await expectLater(repository.open(ExternalEditor.zed, project), throwsException);
    install(system, 'Zed.app');
    await expectLater(
      repository.open(ExternalEditor.zed, p.join(sandbox.path, 'gone')),
      throwsException,
    );
    expect(runs, isEmpty);
    exitCode = 1;
    await expectLater(
      repository.open(ExternalEditor.zed, project),
      throwsA(isA<ProcessException>()),
    );
  });
}
