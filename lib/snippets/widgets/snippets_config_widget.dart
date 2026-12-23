import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/snippets/controller/snippets_controller.dart';

/// Gives the widgets below access to [SnippetsConfigWidgetState].
class SnippetsConfigInhWidget extends InheritedWidget {
  const SnippetsConfigInhWidget({super.key, required this.state, required super.child});

  final SnippetsConfigWidgetState state;

  static SnippetsConfigWidgetState of(BuildContext context) {
    final widget = context
        .getElementForInheritedWidgetOfExactType<SnippetsConfigInhWidget>()
        ?.widget;
    assert(widget != null, 'SnippetsConfigInhWidget was not found in element tree');
    return (widget! as SnippetsConfigInhWidget).state;
  }

  @override
  bool updateShouldNotify(SnippetsConfigInhWidget oldWidget) => false;
}

/// {@template snippets_config_widget}
/// Owns the [SnippetsController] of Settings; the snippets are read when it opens, unless the
/// editor did it before.
/// {@endtemplate}
class SnippetsConfigWidget extends StatefulWidget {
  /// {@macro snippets_config_widget}
  const SnippetsConfigWidget({required this.child, super.key});

  /// The section with the rows.
  final Widget child;

  @override
  State<SnippetsConfigWidget> createState() => SnippetsConfigWidgetState();
}

class SnippetsConfigWidgetState extends State<SnippetsConfigWidget> {
  late final SnippetsController controller;

  @override
  void initState() {
    super.initState();
    controller = SnippetsController(repository: Dependencies.of(context).snippetsRepository)
      ..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnippetsConfigInhWidget(state: this, child: widget.child);
}
