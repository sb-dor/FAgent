import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/usage_stats/controller/usage_stats_controller.dart';
import 'package:flutter_code_agent/usage_stats/data/usage_stats_repository.dart';

/// Gives the widgets below access to [UsageStatsConfigWidgetState].
class UsageStatsConfigInhWidget extends InheritedWidget {
  const UsageStatsConfigInhWidget({super.key, required this.state, required super.child});

  final UsageStatsConfigWidgetState state;

  static UsageStatsConfigWidgetState of(BuildContext context) {
    final widget = context
        .getElementForInheritedWidgetOfExactType<UsageStatsConfigInhWidget>()
        ?.widget;
    assert(widget != null, 'UsageStatsConfigInhWidget was not found in element tree');
    return (widget! as UsageStatsConfigInhWidget).state;
  }

  @override
  bool updateShouldNotify(UsageStatsConfigInhWidget oldWidget) => false;
}

/// {@template usage_stats_config_widget}
/// Owns the [UsageStatsController] and reads the journal when it opens.
/// {@endtemplate}
class UsageStatsConfigWidget extends StatefulWidget {
  /// {@macro usage_stats_config_widget}
  const UsageStatsConfigWidget({required this.child, this.repository, super.key});

  /// The longest period the section can show, in days.
  static const int longest = 90;

  /// The section.
  final Widget child;

  /// Replaces the repository over the database; for tests.
  @visibleForTesting
  final IUsageStatsRepository? repository;

  @override
  State<UsageStatsConfigWidget> createState() => UsageStatsConfigWidgetState();
}

class UsageStatsConfigWidgetState extends State<UsageStatsConfigWidget> {
  late final UsageStatsController controller;

  @override
  void initState() {
    super.initState();
    controller = UsageStatsController(
      repository:
          widget.repository ??
          UsageStatsRepositoryImpl(database: Dependencies.of(context).database),
    );
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  /// Reads the turns of the longest period.
  void load() {
    final now = DateTime.now();
    controller.load(
      since: DateTime(now.year, now.month, now.day - UsageStatsConfigWidget.longest + 1),
    );
  }

  @override
  Widget build(BuildContext context) => UsageStatsConfigInhWidget(state: this, child: widget.child);
}
