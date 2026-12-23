import 'dart:async';
import 'dart:io' as io;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/scripted_lsp_process.dart';

const String _a = '/p/a.dart';
const String _b = '/p/b.dart';
const String _notes = '/p/notes.md';
const String _pubspec = '/p/pubspec.yaml';

const List<DartDiagnostic> _error = <DartDiagnostic>[
  DartDiagnostic(
    range: LspRange(
      start: LspPosition(line: 0, character: 0),
      end: LspPosition(line: 0, character: 1),
    ),
    severity: DartSeverity.error,
    message: 'Undefined name',
  ),
];

void main() {
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  /// Runs [body] on a fake clock with the workspace of a project whose tabs `a.dart`, `b.dart`,
  /// `notes.md` and `pubspec.yaml` are restored in [mode]; a [body] that disposes it says so with
  /// [disposed].
  void testWorkspace(
    String description,
    void Function(FakeAsync async) body, {
    CodeViewMode mode = CodeViewMode.chat,
    bool selected = true,
    bool disposed = false,
  }) => test(description, () {
    fakeAsync((async) {
      analysis = MemoryDartAnalysisRepository();
      workspace = CodeWorkspace(
        projectId: 1,
        root: '/p',
        files: MemoryCodeFilesRepository(
          files: <String, String>{_a: 'a\n', _b: 'b\n', _notes: '# p\n', _pubspec: 'name: p\n'},
        ),
        state: MemoryCodeViewStateRepository(<int, CodeViewState>{
          1: CodeViewState(
            mode: mode,
            tabs: const <String>['a.dart', 'b.dart', 'notes.md', 'pubspec.yaml'],
          ),
        }),
        analysis: analysis,
      )..selected = selected;
      async.flushMicrotasks();
      expect(workspace.tabs.tabs, hasLength(4));
      body(async);
      if (!disposed) workspace.dispose();
      async.elapse(const Duration(seconds: 1));
      expect(async.pendingTimers, isEmpty);
    });
  });

  CodeDocument tab(String path) => workspace.tabs.tabs.singleWhere((tab) => tab.path == path);

  void save(FakeAsync async, String path) {
    workspace.tabs.save(tab(path)).ignore();
    async.flushMicrotasks();
    expect(tab(path).dirty, isFalse);
  }

  testWorkspace('restored Dart tabs in Chat start nothing', (async) {
    async.elapse(const Duration(minutes: 10));

    // Asleep before the first file is opened.
    expect(analysis.rests, <String>['sleep']);
    expect(analysis.calls, isNotEmpty);
  });

  for (final mode in <CodeViewMode>[CodeViewMode.both, CodeViewMode.code]) {
    testWorkspace('${mode.name} wakes it', (async) {
      workspace.tabs.setMode(mode);

      expect(analysis.rests, <String>['sleep', 'wake']);
    });

    testWorkspace('restored in ${mode.name} it is awake', mode: mode, (async) {
      expect(analysis.rests, <String>['sleep', 'wake']);
    });
  }

  testWorkspace('restored in Code but not selected it stays asleep', selected: false, (async) {
    expect(analysis.rests, <String>['sleep']);
  }, mode: CodeViewMode.code);

  testWorkspace('Chat for 4:59 and back: no sleep', mode: CodeViewMode.code, (async) {
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 4, seconds: 59));
    workspace.tabs.setMode(CodeViewMode.both);
    async.elapse(const Duration(minutes: 10));

    expect(analysis.rests, <String>['sleep', 'wake']);
  });

  testWorkspace('Chat for 5:00: one sleep, and Code wakes it again', mode: CodeViewMode.code, (
    async,
  ) {
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 5));
    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);

    async.elapse(const Duration(minutes: 10));
    expect(analysis.rests, hasLength(3));

    workspace.tabs.setMode(CodeViewMode.code);
    expect(analysis.rests, <String>['sleep', 'wake', 'sleep', 'wake']);
  });

  testWorkspace('what happens in the tabs does not start the 5 minutes again', (async) {
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 3));
    workspace.tabs.activate(_b);
    workspace.selected = false;
    async.elapse(const Duration(minutes: 2));

    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
  }, mode: CodeViewMode.code);

  testWorkspace('another project selected counts as hidden', mode: CodeViewMode.both, (async) {
    workspace.selected = false;
    async.elapse(CodeWorkspace.sleepAfter);
    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);

    workspace.selected = true;
    expect(analysis.rests.last, 'wake');
  });

  testWorkspace('an unsaved Dart file puts the sleep off until it is saved', (async) {
    tab(_a).editing.replaceSelection('x');
    tab(_b).editing.replaceSelection('y');
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 6));
    expect(analysis.rests, <String>['sleep', 'wake']);

    save(async, _a);
    expect(analysis.rests, <String>['sleep', 'wake'], reason: 'b.dart is not saved yet');
    save(async, _b);
    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
  }, mode: CodeViewMode.code);

  testWorkspace('an unsaved Dart file closed after 5 minutes lets it sleep', (async) {
    tab(_a).editing.replaceSelection('x');
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 6));
    workspace.tabs.close(_a, discard: true);

    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
  }, mode: CodeViewMode.code);

  testWorkspace('saved within the 5 minutes, it sleeps when they end', (async) {
    tab(_a).editing.replaceSelection('x');
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 2));
    save(async, _a);
    expect(analysis.rests, <String>['sleep', 'wake']);
    async.elapse(const Duration(minutes: 3));

    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
  }, mode: CodeViewMode.code);

  testWorkspace('shown again after an unsaved file put the sleep off, it gets new 5 minutes', (
    async,
  ) {
    tab(_a).editing.replaceSelection('x');
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 6));
    workspace.tabs.setMode(CodeViewMode.code);
    save(async, _a);
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 4, seconds: 59));
    expect(analysis.rests, <String>['sleep', 'wake']);
    async.elapse(const Duration(seconds: 1));

    expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
  }, mode: CodeViewMode.code);

  for (final path in const <String>[_notes, _pubspec]) {
    testWorkspace('an unsaved $path does not put the sleep off', (async) {
      tab(path).editing.replaceSelection('x');
      workspace.tabs.setMode(CodeViewMode.chat);
      async.elapse(const Duration(minutes: 5));

      expect(analysis.rests, <String>['sleep', 'wake', 'sleep']);
    }, mode: CodeViewMode.code);
  }

  testWorkspace('errors the new server does not report are dropped', (async) {
    analysis
      ..push(const DartFileDiagnostics(_a, _error))
      ..push(const DartFileDiagnostics(_b, _error));
    async.flushMicrotasks();
    workspace.tabs.setMode(CodeViewMode.chat);
    async.elapse(const Duration(minutes: 5));
    expect(workspace.filesWithErrors.value, <String>{_a, _b}, reason: 'kept while asleep');

    workspace.tabs.setMode(CodeViewMode.code);
    analysis.endFirstAnalysis(<String>{_b});
    async.flushMicrotasks();

    expect(workspace.filesWithErrors.value, <String>{_b});
    expect(tab(_a).diagnostics.value, isEmpty);
    expect(tab(_b).diagnostics.value, _error);
  }, mode: CodeViewMode.code);

  testWorkspace('dispose cancels the timer', disposed: true, mode: CodeViewMode.code, (async) {
    workspace.tabs.setMode(CodeViewMode.chat);
    workspace
      ..dispose()
      // The window leaves the project after its workspace is closed.
      ..selected = false;
    async.elapse(const Duration(minutes: 10));

    expect(analysis.rests, <String>['sleep', 'wake']);
  });

  /// Runs [body] on a fake clock with a project whose only tab, [path], is restored in Chat, and
  /// the real analysis on scripted servers, which land in `processes`; they answer `initialize`
  /// once `initialized` completes.
  void withServers(
    String path,
    void Function(
      FakeAsync async,
      CodeWorkspace workspace,
      List<ScriptedLspProcess> processes,
      Completer<void> initialized,
    )
    body,
  ) {
    final sdk = io.Directory.systemTemp.createTempSync('fake_sdk');
    addTearDown(() => sdk.deleteSync(recursive: true));
    io.File('${sdk.path}/bin/flutter').createSync(recursive: true);
    fakeAsync((async) {
      final initialized = Completer<void>();
      final processes = <ScriptedLspProcess>[];
      final workspace = CodeWorkspace(
        projectId: 1,
        root: '/p',
        files: MemoryCodeFilesRepository(files: <String, String>{path: 'a\n'}),
        state: MemoryCodeViewStateRepository(<int, CodeViewState>{
          1: CodeViewState(tabs: <String>[path.substring('/p/'.length)]),
        }),
        analysis: DartAnalysisRepositoryImpl(
          root: '/p',
          environment: ShellEnvironment(<String, String>{'PATH': '${sdk.path}/bin'}),
          starter: (executable, arguments, {workingDirectory, environment}) async {
            final process = ScriptedLspProcess(
              onMessage: (process, message) async {
                if (!message.containsKey('id')) return;
                if (message['method'] == 'initialize') await initialized.future;
                process.reply(message, const <String, Object?>{});
              },
            );
            processes.add(process);
            return process;
          },
        ),
      )..selected = true;
      async.flushMicrotasks();
      expect(processes, isEmpty);
      body(async, workspace, processes, initialized);
      workspace.dispose();
    });
  }

  test('Chat, Code, Chat, Code pressed quickly while the server starts: one server, and the file '
      'is analyzed', () {
    withServers(_a, (async, workspace, processes, initialized) {
      for (final mode in <CodeViewMode>[CodeViewMode.code, CodeViewMode.chat, CodeViewMode.code]) {
        workspace.tabs.setMode(mode);
        async.elapse(const Duration(milliseconds: 100));
      }
      initialized.complete();
      async.elapse(const Duration(minutes: 10));

      expect(processes.single.running, isTrue);
      expect(
        processes.single.received.where((m) => m['method'] == 'textDocument/didOpen'),
        hasLength(1),
      );
      expect(workspace.analysis!.status.value, const DartAnalysisStatus.ready());
    });
  });

  test('with only pubspec.yaml open the server starts in Code, not in Chat', () {
    withServers(_pubspec, (async, workspace, processes, initialized) {
      initialized.complete();
      async.elapse(const Duration(minutes: 10));
      expect(processes, isEmpty);

      workspace.tabs.setMode(CodeViewMode.code);
      async.elapse(const Duration(seconds: 1));
      expect(processes.single.running, isTrue);
      expect(workspace.analysis!.status.value, const DartAnalysisStatus.ready());
    });
  });
}
