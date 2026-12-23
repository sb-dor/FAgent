import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/utils/error_util.dart';
import 'package:flutter_code_agent/projects/data/projects_repository.dart' show ProcessRunner;
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

/// The snippets of the editor: the built-in set and the user's file, which is followed on disk.
abstract interface class ISnippetsRepository {
  /// Everything read so far; empty before [load].
  ValueListenable<SnippetLibrary> get library;

  /// Reads the built-in set and the user's file and starts following the file; later calls wait
  /// for the first and do nothing more. Never throws: what cannot be read is logged.
  Future<void> load();

  /// Opens the user's file in the system's editor for JSON; creates it with an example when it is
  /// missing.
  ///
  /// Throws a [io.FileSystemException] when it cannot be created and a [io.ProcessException] when
  /// no app opens it.
  Future<void> openUserFile();

  /// Stops following the file; [library] does not change any more.
  Future<void> dispose();
}

/// [ISnippetsRepository] over an [AssetBundle] and `dart.json` in a folder.
final class SnippetsRepositoryImpl implements ISnippetsRepository {
  /// Creates the repository; nothing is read before [load]. The user's file is `dart.json` in
  /// [folder], which may be missing.
  SnippetsRepositoryImpl({
    required this._bundle,
    required String folder,
    this._runProcess = io.Process.run,
  }) : _folder = folder,
       _path = p.join(folder, 'dart.json');

  final AssetBundle _bundle;
  final String _folder;
  final String _path;
  final ProcessRunner _runProcess;

  /// The asset with the built-in set.
  static const String builtinAsset = 'assets/snippets/dart.json';

  /// The file is read this long after the last change in its folder: an editor may save in steps.
  static const Duration settleDelay = Duration(milliseconds: 200);

  final ValueNotifier<SnippetLibrary> _library = ValueNotifier<SnippetLibrary>(SnippetLibrary());
  List<SnippetTemplate> _builtin = const <SnippetTemplate>[];
  Future<void>? _loading;

  /// The text the user's snippets were read from; `null` without a file.
  String? _userText;

  /// The last read of the user's file; the next one waits for it, so the newest wins. Never holds
  /// an error, which every later read would get.
  Future<void> _reading = Future<void>.value();
  StreamSubscription<io.FileSystemEvent>? _watcher;
  Timer? _settle;
  bool _disposed = false;

  @override
  ValueListenable<SnippetLibrary> get library => _library;

  @override
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      _builtin = readSnippetFile(await _bundle.loadString(builtinAsset));
    } on Object catch (error, stackTrace) {
      ErrorUtil.logError(error, stackTrace, hint: 'the built-in snippets were not read').ignore();
    }
    await _read();
  }

  @override
  Future<void> openUserFile() async {
    await load();
    await _createUserFile();
    // Not left to the watcher: there is none while the folder is missing.
    await _read();
    var result = await _runProcess('open', <String>[_path]);
    if (result.exitCode == 0) return;
    // No app for JSON: the default text editor.
    final arguments = <String>['-t', _path];
    result = await _runProcess('open', arguments);
    if (result.exitCode != 0) {
      throw io.ProcessException('open', arguments, '${result.stderr}'.trim(), result.exitCode);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _settle?.cancel();
    _library.dispose();
    await _watcher?.cancel();
  }

  Future<void> _createUserFile() async {
    final file = io.File(_path);
    if (file.existsSync()) return;
    try {
      await file.create(recursive: true, exclusive: true);
    } on io.PathExistsException {
      // Created meanwhile: it is the user's.
      return;
    }
    await file.writeAsString(_example);
  }

  Future<void> _read() => _reading = _reading.then((_) async {
    try {
      await _readUserFile();
    } on Object catch (error, stackTrace) {
      ErrorUtil.logError(error, stackTrace, hint: 'the snippets were not updated').ignore();
    }
  });

  Future<void> _readUserFile() async {
    if (_disposed) return;
    // Before the read, so that no change after it is missed.
    _watch();
    var user = _library.value.user;
    UserSnippets state;
    try {
      final (:text, :snippets) = await _readInIsolate(_path);
      if (text != _userText) user = snippets;
      _userText = text;
      state = UserSnippets$Loaded(user.length);
    } on io.PathNotFoundException {
      user = const <SnippetTemplate>[];
      _userText = null;
      state = const UserSnippets$Missing();
    } on SnippetFileException catch (error) {
      state = UserSnippets$Broken(error.line, error.problem);
    } on Object catch (error, stackTrace) {
      l.w('Snippets | could not read $_path: $error', stackTrace);
      state = const UserSnippets$Unreadable();
    }
    if (_disposed) return;
    // Another file in the folder changed, or this one was saved as it was.
    final last = _library.value;
    if (state == last.file && identical(user, last.user) && identical(_builtin, last.builtin)) {
      return;
    }
    _library.value = SnippetLibrary(builtin: _builtin, user: user, file: state);
  }

  /// Not on the UI isolate: the file may be large.
  static Future<({String text, List<SnippetTemplate> snippets})> _readInIsolate(String path) =>
      Isolate.run(() {
        final String text;
        try {
          text = utf8.decode(io.File(path).readAsBytesSync());
        } on FormatException {
          throw const SnippetFileException(1, SnippetFileProblem.syntax);
        }
        return (text: text, snippets: readSnippetFile(text));
      });

  /// Follows the folder, not the file: an editor may replace the file. Does nothing while the
  /// folder is missing. After a failure the next read tries again; the failure starts none itself.
  void _watch() {
    if (_watcher != null) return;
    try {
      // Throws when a folder above may not be searched.
      if (!io.Directory(_folder).existsSync()) return;
      _watcher = io.Directory(_folder).watch().listen(
        (_) => _readSoon(),
        onError: (Object error, StackTrace stackTrace) {
          _watcher = null;
          l.w('Snippets | stopped watching $_folder: $error', stackTrace);
        },
        // The folder is gone; the read follows a new one in its place.
        onDone: () {
          _watcher = null;
          _readSoon();
        },
        // No `onDone` after an error: its read would watch, fail and read again without an end.
        cancelOnError: true,
      );
    } on Object catch (error, stackTrace) {
      l.w('Snippets | could not watch $_folder: $error', stackTrace);
    }
  }

  void _readSoon() {
    _settle?.cancel();
    _settle = Timer(settleDelay, _read);
  }

  static const String _example = r'''
{
  // Your snippets for Dart files, in the format of VS Code's dart.json.
  // They work as soon as this file is saved. Tab goes from $1 to $2 and on, and ends at $0.
  //
  // "Set the state": {
  //   "prefix": "sets",
  //   "body": [
  //     "setState(() {",
  //     "  $1",
  //     "});",
  //     "$0"
  //   ],
  //   "description": "setState with a change"
  // }
}
''';
}
