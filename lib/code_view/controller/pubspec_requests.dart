import 'dart:async';

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/completion_requests.dart';
import 'package:flutter_code_agent/code_view/controller/pubspec_word.dart';

/// {@template pubspec_requests}
/// When the analysis is asked about a `pubspec.yaml`. Dart asks at every pause; this asks once per
/// word, because the packages that begin with two letters are about 1 MB, and the list is narrowed
/// here. Only an incomplete answer is asked for again while the word grows.
///
/// The server knows the versions of the project's packages, once it asked pub.dev for them, and of
/// those whose names it resolved. The first empty answer for a version therefore has the package
/// resolved, and the version is asked for once more after that; without such a package after
/// [repeatDelay]. This goes on while the version is typed, and ends when the caret leaves it.
/// {@endtemplate}
final class PubspecRequests {
  /// {@macro pubspec_requests}
  PubspecRequests({
    required this._requests,
    required this._word,
    required this._complete,
    required this._resolve,
  });

  final CompletionRequests _requests;

  /// The word before the caret now.
  final PubspecWord Function() _word;

  /// Asks the server for its entries at a place of the file.
  final Future<DartCompletionAnswer> Function(LspPosition position) _complete;

  /// Asks the server for all about an entry: it looks up a package on pub.dev for that.
  final Future<DartCompletion> Function(DartCompletion completion) _resolve;

  /// How long after an empty answer a version is asked for again.
  static const Duration repeatDelay = Duration(seconds: 3);

  /// The word that was asked about; `null` when no answer to it counts.
  PubspecWord? _asked;

  /// The last answer left entries out.
  bool _incomplete = false;

  Timer? _repeat;

  /// The running [_lookUp]; `null` when there is none or it does not count any more.
  Object? _lookingUp;

  /// The version that is or was looked up while the caret stays there: once is enough.
  PubspecWord? _lookedUp;

  /// Whether the word will be asked about later: once its package was looked up, after
  /// [repeatDelay], or once the server is up.
  bool get waiting => _lookingUp != null || (_repeat?.isActive ?? false) || _requests.unheard;

  /// The user typed: asks if what was asked does not cover the word. `false` when the last answer
  /// is about another word.
  bool onTyped() {
    final word = _word();
    if (_asked case final asked? when word.continues(asked)) {
      if (_incomplete) _requests.askSoon();
      return true;
    }
    if (_lookedUp case final lookedUp? when !word.isWhere(lookedUp)) forget();
    _asked = null;
    _incomplete = false;
    word.opensList ? _requests.askSoon() : _requests.drop();
    return false;
  }

  /// Asks about the word before the caret now (⌃Space), where the server can complete one.
  void askNow() {
    forget();
    _word().isCompletable ? _requests.askNow() : _requests.drop();
  }

  /// A completion was inserted: after a package its version is asked for.
  void onInserted() {
    final word = _word();
    if (word.isValue && word.text.isEmpty) askNow();
  }

  /// A request goes out.
  void onAsked() => _asked = _word();

  /// Takes the [answer] to the newest request.
  void onAnswer(DartCompletionAnswer answer) {
    // It says nothing; the server is asked once it is up.
    if (_requests.unheard) return;
    final word = _word();
    _incomplete = answer.incomplete;
    if (answer.items.isNotEmpty) _stopRepeat();
    if (answer.items.isEmpty && word.isValue) {
      if (_lookedUp == null) _lookUp(word).ignore();
    } else if (_incomplete && word.text != _asked?.text) {
      _requests.askNow();
    }
  }

  /// Has the server look up the package whose version [version] is, and asks for that again. Only
  /// one the server offers itself: the name of a private package is not sent to pub.dev.
  Future<void> _lookUp(PubspecWord version) async {
    _lookedUp = version;
    final lookUp = _lookingUp = Object();
    final (:items, incomplete: _) = await _complete(version.keyEnd);
    if (!identical(lookUp, _lookingUp)) return;
    final package = items
        .where((item) => item.data != null && item.insertText == '${version.key}: ')
        .firstOrNull;
    if (package == null) {
      _lookingUp = null;
      _repeat = Timer(repeatDelay, _askAgain);
      return;
    }
    await _resolve(package);
    if (identical(lookUp, _lookingUp)) _askAgain();
  }

  void _askAgain() {
    _stopRepeat();
    _requests.askNow();
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _lookingUp = null;
  }

  /// No answer counts any more, and nothing is asked for again.
  void forget() {
    _stopRepeat();
    _lookedUp = null;
    _incomplete = false;
    _asked = null;
  }
}
