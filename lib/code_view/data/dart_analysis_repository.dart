import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/dart_analysis_server.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_connection.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_process.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

/// The Dart analysis of one project: the files the Code view has open, completion, and the
/// server's errors. Only `.dart` files and `pubspec.yaml` take part.
abstract interface class IDartAnalysisRepository {
  /// [path] is open with [text]; the first file the server knows starts it unless the analysis
  /// sleeps.
  void open(String path, String text);

  /// The open [path] now reads [text]; sent once the edits pause.
  void change(String path, String text);

  /// [path] is closed.
  void close(String path);

  /// The completions at [position] of [path], whose text is [text] now; empty without a server.
  Future<DartCompletionAnswer> complete(String path, String text, LspPosition position);

  /// The signature of the call around [position] of [path] (whose text is [text] now); `null`
  /// outside a call or without a server.
  Future<DartSignature?> signature(String path, String text, LspPosition position);

  /// [completion] with what the server sends only on demand (an `import`).
  Future<DartCompletion> resolve(DartCompletion completion);

  /// The declaration and dartdoc of the name at [position] of [path] (whose text is [text] now);
  /// `null` without one or without a server.
  Future<DartHover?> hover(String path, String text, LspPosition position);

  /// Where the name at [position] of [path] is declared; empty without a server, `null` when the
  /// search failed or did not finish in time.
  Future<List<LspLocation>?> definition(String path, String text, LspPosition position);

  /// Where the type of the name at [position] of [path] is declared; empty without a server, `null`
  /// when the search failed or did not finish in time.
  Future<List<LspLocation>?> typeDefinition(String path, String text, LspPosition position);

  /// Every use of the name at [position] of [path], its declaration included; empty without a
  /// server, `null` when the search failed or did not finish within a minute.
  Future<List<LspLocation>?> references(String path, String text, LspPosition position);

  /// The name at [position] of [path] (whose text is [text] now) that can be changed, or why it
  /// cannot; both `null` without a server, `null` on an error or a timeout.
  Future<DartRenameStart?> prepareRename(String path, String text, LspPosition position);

  /// What changes when the name at [position] of [path] (whose text is [text] now) becomes
  /// [newName], or why it cannot; both `null` without a server or for code it cannot read, `null`
  /// on an error or when it did not finish within a minute. When the project changes while the
  /// server searches, it is asked again, [DartAnalysisRepositoryImpl.maxTries] times in all; so are
  /// [prepareRename] and [definition].
  Future<DartRenameAnswer?> rename(String path, String text, LspPosition position, String newName);

  /// The imports to correct when the file [from] becomes [to]; an edit without files when there are
  /// none, `null` when that is not known: without a server, on an error or a timeout. Asked once the
  /// first analysis is over.
  Future<DartProjectEdit?> importsFor({required String from, required String to});

  /// The member the one declared at [position] of [path] overrides, or that there is none; `path`
  /// need not be open. `null` when that is not known: without a server, on an error or a timeout.
  /// Asked again like [rename] when the project changes meanwhile.
  Future<DartOverridden?> overridden(String path, LspPosition position);

  /// The declarations of [path] (whose text is [text] now), nested as in the source; empty without
  /// a server.
  Future<List<DartSymbol>> documentSymbols(String path, String text);

  /// The edits that format [path] (whose text is [text] now); `null` when the server cannot within
  /// 2 s (no server, a syntax error).
  Future<List<LspTextEdit>?> format(String path, String text);

  /// The fixes and changes at [range] of [path] (whose text is [text] now), with [forBulb] only the
  /// fixes and the changes of widgets; empty without a server, `null` on an error or a timeout.
  Future<List<DartCodeAction>?> codeActions(
    String path,
    String text,
    LspRange range, {
    bool forBulb,
  });

  /// Runs [command] of an action of [path] (whose text is [text] now) and returns what it wants
  /// changed; empty without a server, `null` on an error or a timeout.
  Future<DartActionResult?> perform(String path, String text, DartActionCommand command);

  /// The server's errors and warnings, a file at a time.
  Stream<DartFileDiagnostics> get diagnostics;

  /// The closing labels of the open files, a file at a time. None come for a file while an edit
  /// of it was not sent yet: their lines are those of the older text. An event can still belong to
  /// the text sent just before (a request sends an edit at once); newer ones follow it.
  Stream<DartFileLabels> get labels;

  /// The files a server reported on (errors or none) by the end of its first analysis: one event
  /// for every started server.
  Stream<Set<String>> get analyzed;

  /// What the analysis is doing.
  ValueListenable<DartAnalysisStatus> get status;

  /// Stops the server until [wake] and goes on keeping the text of the open files. Completes when
  /// the server has exited, or runs again because of a [wake] meanwhile. An unavailable analysis
  /// stays unavailable.
  Future<void> sleep();

  /// Ends [sleep]: the server starts when a file it knows is open. A new analysis is awake. An
  /// unavailable one stays unavailable.
  void wake();

  /// Stops the server and, unless the analysis sleeps, starts it again with the open files; the
  /// only way out of an unavailable analysis.
  Future<void> restart();

  /// Stops the server.
  Future<void> dispose();
}

/// [IDartAnalysisRepository] on the project's `dart language-server` (the `dart` next to the
/// project's `flutter`, fvm included).
final class DartAnalysisRepositoryImpl implements IDartAnalysisRepository {
  /// Creates the repository of the project in [root].
  DartAnalysisRepositoryImpl({
    required this._root,
    required this._environment,
    this._starter = startGroupedLspProcess,
  });

  final String _root;
  final ShellEnvironment _environment;
  final LspProcessStarter _starter;

  /// How long edits must pause before the text is sent.
  static const Duration changeDelay = Duration(milliseconds: 300);

  /// How often [prepareRename], [definition], [rename] and [overridden] ask a server that says that
  /// the project changed meanwhile.
  static const int maxTries = 3;

  /// How long they wait before they ask again.
  static const Duration retryPause = Duration(milliseconds: 200);

  final ValueNotifier<DartAnalysisStatus> _status = ValueNotifier<DartAnalysisStatus>(
    const DartAnalysisStatus.idle(),
  );
  final StreamController<DartFileDiagnostics> _diagnostics =
      StreamController<DartFileDiagnostics>.broadcast();
  final StreamController<Set<String>> _analyzed = StreamController<Set<String>>.broadcast();
  final StreamController<DartFileLabels> _labels = StreamController<DartFileLabels>.broadcast();

  /// The open files: their text as the server has it, and its version.
  final Map<String, ({String text, int version})> _open = <String, ({String text, int version})>{};

  /// Text not sent yet, by file.
  final Map<String, String> _pending = <String, String>{};
  final Map<String, Timer> _timers = <String, Timer>{};

  /// The last labels held back because an edit of their file was not sent yet, by file.
  final Map<String, DartFileLabels> _heldLabels = <String, DartFileLabels>{};

  DartAnalysisServer? _server;

  /// Completed once the first analysis of the [_server] is over, or that server is gone; every start
  /// makes a new one. The status is ready before that analysis begins, too.
  Completer<void> _firstAnalysis = Completer<void>();

  /// Whether a server should run once a file it knows is open.
  bool _awake = true;

  /// Completed when the server that starts or runs now must stop ([sleep], [restart], [dispose]);
  /// every start makes a new one.
  Completer<void> _stopAsked = Completer<void>();

  /// The running [_settle]; `null` when the server is as it should be.
  Completer<void>? _settling;
  final List<StreamSubscription<Object?>> _subscriptions = <StreamSubscription<Object?>>[];
  bool _disposed = false;

  @override
  ValueListenable<DartAnalysisStatus> get status => _status;

  @override
  Stream<DartFileDiagnostics> get diagnostics => _diagnostics.stream;

  @override
  Stream<DartFileLabels> get labels => _labels.stream;

  @override
  Stream<Set<String>> get analyzed => _analyzed.stream;

  void _setStatus(DartAnalysisStatus status) {
    if (!_disposed) _status.value = status;
  }

  @override
  void open(String path, String text) {
    if (_disposed || !isAnalyzedFile(path) || _open.containsKey(path)) return;
    _open[path] = (text: text, version: 1);
    final server = _server;
    if (server != null) {
      server.open(path, text, 1);
    } else {
      _settle().ignore();
    }
  }

  /// Whether a server is missing.
  bool get _wantsServer =>
      !_disposed &&
      _awake &&
      _open.isNotEmpty &&
      _server == null &&
      _status.value is! DartAnalysis$UnavailableState;

  /// Stops and starts servers, one after another, until the last state asked for is reached. One
  /// run at a time does it all, so there are never two servers; a call meanwhile waits for it.
  Future<void> _settle() async {
    if (_settling case final running?) return running.future;
    final settling = _settling = Completer<void>();
    try {
      while (true) {
        final server = _server;
        if (server != null && _stopAsked.isCompleted) {
          await _stop(server);
        } else if (_wantsServer) {
          await _start();
        } else {
          break;
        }
      }
    } on Object catch (error, stackTrace) {
      // Nobody waits for the outcome, so it is told here. Without a half-started server the next
      // [open] or [wake] can start one.
      l.w('Dart analysis | starting or stopping the server failed: $error', stackTrace);
      if (_server case final server?) {
        await _stop(server);
      } else {
        _setStatus(const DartAnalysisStatus.idle());
      }
    } finally {
      _settling = null;
      settling.complete();
    }
  }

  /// Asks the server that starts or runs to stop.
  void _askToStop() {
    if (!_stopAsked.isCompleted) _stopAsked.complete();
  }

  Future<void> _stop(DartAnalysisServer server) async {
    _forget();
    _setStatus(const DartAnalysisStatus.idle());
    try {
      await server.dispose();
    } on Object catch (error, stackTrace) {
      l.w('Dart analysis | the server did not stop: $error', stackTrace);
    }
  }

  Future<void> _start() async {
    final flutter = flutterExecutableFor(_root, which: _environment.which);
    if (flutter == null) {
      _setStatus(const DartAnalysisStatus.unavailable(reason: 'dart not found'));
      return;
    }
    final stopAsked = _stopAsked = Completer<void>();
    _setStatus(const DartAnalysisStatus.starting());
    final DartAnalysisServer server;
    try {
      server = await DartAnalysisServer.start(
        executable: p.join(p.dirname(flutter), 'dart'),
        root: _root,
        environment: _environment.variables,
        starter: _starter,
        cancel: stopAsked.future,
      );
    } on Object catch (error, stackTrace) {
      // Nobody needs this server any more: that it did not start is no failure.
      if (stopAsked.isCompleted) {
        _setStatus(const DartAnalysisStatus.idle());
        return;
      }
      l.w('Dart analysis | the server did not start: $error', stackTrace);
      _setStatus(DartAnalysisStatus.unavailable(reason: '$error'));
      return;
    }
    _server = server;
    _firstAnalysis = Completer<void>();
    // [_settle] stops it.
    if (stopAsked.isCompleted) return;
    _listen(server);
    // Before the status says ready: who waits for that asks about an open file at once.
    _openAll(server);
    _setStatus(const DartAnalysisStatus.ready());
  }

  void _listen(DartAnalysisServer server) {
    final reported = <String>{};
    var analyzing = false;
    var analyzedOnce = false;
    _subscriptions
      ..add(
        server.diagnostics.listen((diagnostics) {
          if (!analyzedOnce) reported.add(diagnostics.path);
          if (!_diagnostics.isClosed) _diagnostics.add(diagnostics);
        }),
      )
      ..add(
        server.labels.listen((labels) {
          // Held back: [_flush] drops them when it sends the newer text, for which the server
          // publishes again, and passes them on when there is nothing to send.
          if (_pending.containsKey(labels.path)) {
            _heldLabels[labels.path] = labels;
          } else {
            _publish(labels);
          }
        }),
      )
      ..add(
        server.analyzing.listen((now) {
          if (analyzing && !now && !analyzedOnce) {
            analyzedOnce = true;
            _firstAnalysis.complete();
            if (!_analyzed.isClosed) _analyzed.add(reported);
          }
          analyzing = now;
          _setStatus(now ? const DartAnalysisStatus.analyzing() : const DartAnalysisStatus.ready());
        }),
      );
    unawaited(
      server.exited.then((_) {
        // One that was asked to stop is forgotten by now.
        if (_disposed || !identical(_server, server)) return;
        _forget();
        _setStatus(const DartAnalysisStatus.unavailable(reason: 'the server stopped'));
      }),
    );
  }

  void _publish(DartFileLabels labels) {
    if (!_labels.isClosed) _labels.add(labels);
  }

  /// Opens every open file on the new [server], with its current text at version 1.
  void _openAll(DartAnalysisServer server) {
    for (final path in _open.keys.toList()) {
      _timers.remove(path)?.cancel();
      final text = _pending.remove(path) ?? _open[path]!.text;
      _open[path] = (text: text, version: 1);
      server.open(path, text, 1);
    }
  }

  @override
  void change(String path, String text) {
    if (!_open.containsKey(path)) return;
    _pending[path] = text;
    _timers[path]?.cancel();
    _timers[path] = Timer(changeDelay, () => _flush(path));
  }

  /// Sends the pending text of [path] (or [text] when it differs from what the server has).
  void _flush(String path, [String? text]) {
    _timers.remove(path)?.cancel();
    final pending = text ?? _pending.remove(path);
    _pending.remove(path);
    final file = _open[path];
    if (pending == null || file == null) return;
    final held = _heldLabels.remove(path);
    if (pending == file.text) {
      // The edit was taken back before it was sent: the server will not publish them again.
      if (held != null) _publish(held);
      return;
    }
    final version = file.version + 1;
    _open[path] = (text: pending, version: version);
    _server?.change(path, pending, version);
  }

  @override
  void close(String path) {
    _timers.remove(path)?.cancel();
    _pending.remove(path);
    _heldLabels.remove(path);
    if (_open.remove(path) != null) _server?.close(path);
  }

  @override
  Future<DartCompletionAnswer> complete(String path, String text, LspPosition position) => _ask(
    path,
    text,
    (items: const <DartCompletion>[], incomplete: false),
    (server) => server.complete(path, position),
  );

  @override
  Future<DartCompletion> resolve(DartCompletion completion) async {
    final server = _server;
    if (server == null || completion.data == null) return completion;
    try {
      return await server.resolve(completion);
    } on Object catch (error) {
      l.v('Dart analysis | resolve failed: $error');
      return completion;
    }
  }

  /// Sends [text] of the open [path] and asks [request]; [fallback] without a server or on an
  /// error.
  Future<T> _ask<T>(
    String path,
    String text,
    T fallback,
    Future<T> Function(DartAnalysisServer server) request,
  ) async {
    final server = _server;
    if (server == null || !_open.containsKey(path)) return fallback;
    _flush(path, text);
    return _attempt(fallback, () => request(server));
  }

  /// The answer of [request]; [fallback] on an error.
  Future<T> _attempt<T>(T fallback, Future<T> Function() request) async {
    try {
      return await request();
    } on Object catch (error) {
      l.v('Dart analysis | request failed: $error');
      return fallback;
    }
  }

  /// Sends what was not sent yet, of every file but [except]: for a request whose answer reaches
  /// other files than the one asked about.
  void _flushAll({String? except}) {
    for (final path in _pending.keys.toList()) {
      if (path != except) _flush(path);
    }
  }

  @override
  Future<DartSignature?> signature(String path, String text, LspPosition position) =>
      _ask<DartSignature?>(path, text, null, (server) => server.signature(path, position));

  @override
  Future<DartHover?> hover(String path, String text, LspPosition position) =>
      _ask<DartHover?>(path, text, null, (server) => server.hover(path, position));

  /// [_ask] that tells an empty answer from a failure: [empty] without a server, `null` on an error.
  Future<T?> _search<T>(
    String path,
    String text,
    T empty,
    Future<T> Function(DartAnalysisServer server) request,
  ) async => _server == null || !_open.containsKey(path)
      ? empty
      : await _ask<T?>(path, text, null, request);

  /// [_search] for places.
  Future<List<LspLocation>?> _locate(
    String path,
    String text,
    Future<List<LspLocation>> Function(DartAnalysisServer server) request,
  ) => _search(path, text, const <LspLocation>[], request);

  @override
  Future<List<LspLocation>?> definition(String path, String text, LspPosition position) =>
      _locate(path, text, (server) => _patiently(() => server.definition(path, position)));

  @override
  Future<List<LspLocation>?> typeDefinition(String path, String text, LspPosition position) =>
      _locate(path, text, (server) => server.typeDefinition(path, position));

  @override
  Future<List<LspLocation>?> references(String path, String text, LspPosition position) =>
      _locate(path, text, (server) => server.references(path, position));

  @override
  Future<DartRenameStart?> prepareRename(String path, String text, LspPosition position) =>
      _search<DartRenameStart>(path, text, (
        target: null,
        message: null,
      ), (server) => _patiently(() => server.prepareRename(path, position)));

  @override
  Future<DartRenameAnswer?> rename(String path, String text, LspPosition position, String newName) {
    _flushAll(except: path);
    return _search<DartRenameAnswer>(path, text, (
      edit: null,
      message: null,
    ), (server) => _patiently(() => server.rename(path, position, newName)));
  }

  /// The answer to [request], asked for again after a pause while the server says that the project
  /// changed meanwhile.
  Future<T> _patiently<T>(Future<T> Function() request) async {
    for (var asked = 1; ; asked++) {
      try {
        return await request();
      } on LspRequestException catch (error) {
        if (error.code != DartAnalysisServer.contentModified || asked == maxTries) rethrow;
      }
      await Future<void>.delayed(retryPause);
      _flushAll();
    }
  }

  @override
  Future<DartProjectEdit?> importsFor({required String from, required String to}) async {
    final server = _server;
    if (server == null) return null;
    return _attempt(null, () async {
      // Until then the server knows only some of the files, and leaves out the imports of the others
      // without a hint.
      await _firstAnalysis.future.timeout(DartAnalysisServer.searchTimeout);
      if (!identical(server, _server)) return null;
      _flushAll();
      return server.renameFile(from: from, to: to);
    });
  }

  @override
  Future<DartOverridden?> overridden(String path, LspPosition position) async {
    final server = _server;
    if (server == null) return null;
    // The answer is about another file as often as not.
    _flushAll();
    return _attempt<DartOverridden?>(
      null,
      () async => (place: await _patiently(() => server.overridden(path, position))),
    );
  }

  @override
  Future<List<DartSymbol>> documentSymbols(String path, String text) =>
      _ask(path, text, const <DartSymbol>[], (server) => server.documentSymbols(path));

  @override
  Future<List<LspTextEdit>?> format(String path, String text) =>
      _ask<List<LspTextEdit>?>(path, text, null, (server) => server.format(path));

  @override
  Future<List<DartCodeAction>?> codeActions(
    String path,
    String text,
    LspRange range, {
    bool forBulb = false,
  }) => _search(
    path,
    text,
    const <DartCodeAction>[],
    (server) => server.codeActions(path, range, forBulb: forBulb),
  );

  @override
  Future<DartActionResult?> perform(String path, String text, DartActionCommand command) =>
      _search<DartActionResult>(path, text, (
        edit: null,
        message: null,
      ), (server) => server.perform(command));

  /// Drops the current server without stopping it (it is gone or being stopped).
  void _forget() {
    for (final subscription in _subscriptions) {
      subscription.cancel().ignore();
    }
    _subscriptions.clear();
    _heldLabels.clear();
    _server = null;
    if (!_firstAnalysis.isCompleted) _firstAnalysis.complete();
  }

  @override
  Future<void> sleep() async {
    if (_disposed) return;
    _awake = false;
    _askToStop();
    await _settle();
  }

  @override
  void wake() {
    if (_disposed) return;
    _awake = true;
    _settle().ignore();
  }

  @override
  Future<void> restart() async {
    if (_disposed) return;
    if (_status.value is DartAnalysis$UnavailableState) {
      _setStatus(const DartAnalysisStatus.idle());
    }
    _askToStop();
    await _settle();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _askToStop();
    await _settle();
    await _diagnostics.close();
    await _analyzed.close();
    await _labels.close();
    _status.dispose();
  }
}
