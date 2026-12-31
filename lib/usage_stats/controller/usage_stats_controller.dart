import 'package:control/control.dart';
import 'package:flutter_code_agent/usage_stats/data/usage_stats_repository.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'usage_stats_controller.freezed.dart';

/// What the agents used.
@freezed
sealed class UsageStatsState with _$UsageStatsState {
  /// Nobody asked yet.
  const factory UsageStatsState.initial() = UsageStats$InitialState;

  /// The journal is being read.
  const factory UsageStatsState.inProgress() = UsageStats$InProgressState;

  /// The turns of the longest period.
  const factory UsageStatsState.completed(List<TurnRecord> turns) = UsageStats$CompletedState;

  /// The journal could not be read.
  const factory UsageStatsState.error(Object error) = UsageStats$ErrorState;
}

/// Reads the turns of the last days.
final class UsageStatsController extends StateController<UsageStatsState>
    with SequentialControllerHandler {
  /// Creates the controller.
  UsageStatsController({
    required this._repository,
    super.initialState = const UsageStatsState.initial(),
  });

  final IUsageStatsRepository _repository;

  /// Reads the turns that ended at [since] or later.
  void load({required DateTime since}) => handle(() async {
    setState(const UsageStatsState.inProgress());
    setState(UsageStatsState.completed(await _repository.turns(since: since)));
  }, error: (error, stackTrace) async => setState(UsageStatsState.error(error)));
}
