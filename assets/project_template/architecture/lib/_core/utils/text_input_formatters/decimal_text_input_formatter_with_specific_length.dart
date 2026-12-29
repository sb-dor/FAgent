import 'package:flutter/services.dart';

/// Lets only a number with any count of decimals be typed, and none above [maxValue].
///
/// [minValue] does not stop the typing: with a minimum of 5 the `1` of `10` is already below it.
/// Check the finished text with [isInRange].
class DecimalTextInputFormatterWithSpecificLength extends TextInputFormatter {
  DecimalTextInputFormatterWithSpecificLength({required this.minValue, required this.maxValue});

  final double minValue;
  final double maxValue;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final regEx = RegExp(r'^\d*\.?\d*$');
    final newText = newValue.text;

    if (!regEx.hasMatch(newText)) {
      return oldValue;
    }

    final numericValue = double.tryParse(newText);
    if (numericValue != null && numericValue > maxValue) {
      return oldValue;
    }

    return newValue;
  }

  /// Whether [text] is a number between [minValue] and [maxValue]: for the validator of the field.
  bool isInRange(String text) {
    final value = double.tryParse(text);
    return value != null && value >= minValue && value <= maxValue;
  }
}
