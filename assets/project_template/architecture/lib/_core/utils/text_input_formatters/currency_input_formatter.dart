import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Formats the digits typed into a field as an amount of money in [locale]: they fill it from the
/// smallest unit up, so `1`, `2`, `3` gives `$0.01`, `$0.12`, `$1.23`.
class CurrencyInputFormatter extends TextInputFormatter {
  /// Creates the formatter.
  CurrencyInputFormatter(this.locale) : _format = NumberFormat.simpleCurrency(locale: locale);

  /// The locale of the currency and of its digits, for example `en_US`.
  final String locale;

  final NumberFormat _format;

  /// A `double` holds this many digits exactly.
  static const int _maxDigits = 15;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = _digitsOf(newValue.text);
    final deleted = newValue.text.length < oldValue.text.length;
    // The currency sign or a separator was deleted: the digit before it goes instead.
    if (deleted && digits.isNotEmpty && digits == _digitsOf(oldValue.text)) {
      digits = digits.substring(0, digits.length - 1);
    }
    final amount = int.tryParse(digits.isEmpty ? '0' : digits);
    if (amount == null || '$amount'.length > _maxDigits) return oldValue;
    if (digits.isEmpty || (deleted && amount == 0)) return TextEditingValue.empty;

    final text = _format.format(amount / math.pow(10, _format.decimalDigits ?? 2));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// The digits of [text] as `0`-`9`: some locales write them with signs of their own.
  String _digitsOf(String text) {
    final zero = _format.symbols.ZERO_DIGIT.codeUnitAt(0);
    final digits = StringBuffer();
    for (final unit in text.codeUnits) {
      for (final first in <int>{0x30, zero}) {
        if (unit >= first && unit <= first + 9) digits.write(unit - first);
      }
    }
    return digits.toString();
  }
}
