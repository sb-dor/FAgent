import 'package:material_ui/material_ui.dart';

/// [time] for people: the time of today, with the day before it on any other day.
String momentText(BuildContext context, DateTime time) {
  final material = MaterialLocalizations.of(context);
  final local = time.toLocal();
  final clock = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return DateUtils.isSameDay(local, DateTime.now())
      ? clock
      : '${material.formatMediumDate(local)}, $clock';
}
