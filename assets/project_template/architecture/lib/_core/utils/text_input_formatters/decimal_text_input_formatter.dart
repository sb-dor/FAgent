import 'package:flutter/services.dart';

/// Lets only a number with up to two decimals be typed, and none above [maxValue].
///
/// [minValue] does not stop the typing: with a minimum of 5 the `1` of `10` is already below it.
/// Check the finished text with [isInRange].
class DecimalTextInputFormatter extends TextInputFormatter {
  DecimalTextInputFormatter({this.minValue, this.maxValue});

  final double? minValue;
  final double? maxValue;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final regEx = RegExp(r'^\d*\.?\d{0,2}$');
    final newText = newValue.text;

    if (!regEx.hasMatch(newText)) {
      return oldValue;
    }

    if (newText.isEmpty || newText == '.') {
      return newValue;
    }

    final numericValue = double.tryParse(newText);
    if (numericValue != null) {
      if (maxValue != null && numericValue > maxValue!) {
        return oldValue;
      }
    }

    return newValue;
  }

  /// Whether [text] is a number between [minValue] and [maxValue]: for the validator of the field.
  bool isInRange(String text) {
    final value = double.tryParse(text);
    return value != null && value >= (minValue ?? value) && value <= (maxValue ?? value);
  }
}
