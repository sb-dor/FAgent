import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';

/// {@template completion_requests}
/// When the analysis is asked for completions, and which of its answers count: the one to the newest
/// request, unless that was dropped. A server that slept or was starting is asked again once it is
/// up.
/// {@endtemplate}
final class CompletionRequests {
  /// {@macro completion_requests}
  CompletionRequests({
    required this._ask,
    required this._status,
    required this._onAnswer,
    required this._onLate,
  }) {
    _status.addListener(_onStatus);
  }

  /// Asks about the text and the caret of now.
  final Future<DartCompletionAnswer> Function() _ask;

  final ValueListenable<DartAnalysisStatus> _status;

  /// Takes the answer to the newest request.
  final ValueChanged<DartCompletionAnswer> _onAnswer;

  /// [patience] is over and there is no answer.
  final VoidCallback _onLate;

  /// How long typing must pause before the analysis is asked, for completions and parameter hints.
  static const Duration requestDelay = Duration(milliseconds: 50);

  /// How long an answer may take from the last edit before something is shown without it.
  static const Duration patience = Duration(milliseconds: 300);

  Timer? _delay;
  Timer? _late;

  /// Grows with every request and every drop; an answer to an older one does not count.
  int _newest = 0;

  /// The newest request found no server that is up, so its answer says nothing: it is sent again
  /// once one is.
  bool get unheard => _unheard;
  bool _unheard = false;

  /// Whether an answer is on its way, or will be asked for after the pause.
  bool get pending => _pending;
  bool _pending = false;

  bool get _serverIsUp => switch (_status.value) {
    DartAnalysis$ReadyState() || DartAnalysis$AnalyzingState() => true,
    _ => false,
  };

  /// Asks once typing pauses for [requestDelay].
  void askSoon() {
    _expect();
    _delay = Timer(requestDelay, _send);
  }

  /// Asks at once.
  void askNow() {
    _expect();
    _send().ignore();
  }

  void _expect() {
    drop();
    _pending = true;
    _late = Timer(patience, _onLate);
  }

  Future<void> _send() async {
    final request = ++_newest;
    _pending = true;
    _unheard = !_serverIsUp;
    final answer = await _ask();
    if (request != _newest) return;
    // One that stopped meanwhile answers with nothing.
    if (!_serverIsUp) _unheard = true;
    _late?.cancel();
    _pending = false;
    _onAnswer(answer);
  }

  void _onStatus() {
    if (_unheard && _serverIsUp) _send().ignore();
  }

  /// Nobody waits for an answer any more: none counts until the next request.
  void drop() {
    _newest++;
    _delay?.cancel();
    _late?.cancel();
    _pending = false;
    _unheard = false;
  }

  /// Stops the timers and the listening.
  void dispose() {
    drop();
    _status.removeListener(_onStatus);
  }
}
