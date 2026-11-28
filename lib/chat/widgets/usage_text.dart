import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// {@template usage_text}
/// Token counts, shares and costs in the app's language.
/// {@endtemplate}
final class UsageText {
  /// {@macro usage_text}
  UsageText.of(BuildContext context) : _locale = Localizations.localeOf(context).toLanguageTag();

  final String _locale;

  /// [count] tokens, short: `950`, `39K`, `1.2M`.
  String tokens(int count) => NumberFormat.compact(locale: _locale).format(count);

  /// [fraction] of the context window: `4%`.
  String percent(double fraction) => NumberFormat.percentPattern(_locale).format(fraction);

  /// [cost] in its currency: `$0.09`.
  String cost(UsageCost cost) =>
      NumberFormat.simpleCurrency(locale: _locale, name: cost.currency).format(cost.amount);
}
