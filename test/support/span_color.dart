import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The color [text] is drawn in: of the first span whose trimmed text it is, with what the spans
/// around it give. `null` when no span is exactly [text].
Color? spanColorOf(WidgetTester tester, String text) {
  Color? found;
  bool visit(InlineSpan span, Color? inherited) {
    if (span is! TextSpan) return true;
    final color = span.style?.color ?? inherited;
    if (span.text?.trim() == text) {
      found = color;
      return false;
    }
    return (span.children ?? const <InlineSpan>[]).every((child) => visit(child, color));
  }

  for (final rich in tester.widgetList<RichText>(find.byType(RichText, skipOffstage: false))) {
    if (!visit(rich.text, null)) return found;
  }
  // Selectable text is an EditableText, which draws without a RichText.
  for (final editable in tester.stateList<EditableTextState>(find.byType(EditableText))) {
    if (!visit(editable.buildTextSpan(), null)) return found;
  }
  return null;
}
