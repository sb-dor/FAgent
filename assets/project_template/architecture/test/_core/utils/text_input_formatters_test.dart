import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/currency_input_formatter.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/decimal_text_input_formatter.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/decimal_text_input_formatter_with_specific_length.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/decimal_text_input_space_formatter.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/decimal_text_input_space_formatter_with_specific_length.dart';
import 'package:{{package}}/_core/utils/text_input_formatters/integer_text_input_space_formatter.dart';

/// A field with the cursor at the end of [text].
TextEditingValue _field(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

/// What a field shows after [keys] are typed one by one at the end of [start].
String _type(TextInputFormatter formatter, String keys, {String start = ''}) {
  var value = _field(start);
  for (final key in keys.split('')) {
    value = formatter.formatEditUpdate(value, _field('${value.text}$key'));
  }
  return value.text;
}

/// What a field with [text] shows after [times] presses of backspace at its end.
String _backspace(TextInputFormatter formatter, String text, {int times = 1}) {
  var value = _field(text);
  for (var i = 0; i < times; i++) {
    final shorter = value.text.isEmpty ? '' : value.text.substring(0, value.text.length - 1);
    value = formatter.formatEditUpdate(value, _field(shorter));
  }
  return value.text;
}

void main() {
  group('CurrencyInputFormatter', () {
    test('every digit moves the amount one place to the left', () {
      final formatter = CurrencyInputFormatter('en_US');
      expect(_type(formatter, '1'), r'$0.01');
      expect(_type(formatter, '12'), r'$0.12');
      expect(_type(formatter, '123456'), r'$1,234.56');
    });

    test('ignores what is not a digit', () {
      expect(_type(CurrencyInputFormatter('en_US'), '1a2'), r'$0.12');
      expect(_type(CurrencyInputFormatter('en_US'), 'a'), isEmpty);
    });

    test('backspace takes the last digit, then empties the field', () {
      final formatter = CurrencyInputFormatter('en_US');
      expect(_backspace(formatter, r'$1.23'), r'$0.12');
      expect(_backspace(formatter, r'$0.01'), isEmpty);
    });

    test('backspace works where the currency sign is last', () {
      final formatter = CurrencyInputFormatter('ru_RU');
      final typed = _type(formatter, '123');
      expect(typed, startsWith('1,23'));
      expect(_backspace(formatter, typed), startsWith('0,12'));
    });

    test('a currency without a minor unit has no decimals', () {
      expect(_type(CurrencyInputFormatter('ja_JP'), '123'), contains('123'));
    });

    test('reads the digits of the locale', () {
      final typed = _type(CurrencyInputFormatter('ar_EG'), '12');
      expect(typed, contains('١٢'));
    });

    test('an amount too long to be exact is not taken', () {
      final formatter = CurrencyInputFormatter('en_US');
      final longest = _type(formatter, '9' * 15);
      expect(_type(formatter, '9', start: longest), longest);
    });
  });

  group('a minimum', () {
    test('does not stop a number whose first digit is below it', () {
      expect(_type(DecimalTextInputFormatter(minValue: 5), '10'), '10');
      expect(
        _type(DecimalTextInputFormatterWithSpecificLength(minValue: 5, maxValue: 99), '10'),
        '10',
      );
    });

    test('is checked when the number is complete', () {
      final formatter = DecimalTextInputFormatter(minValue: 5, maxValue: 99);
      expect(formatter.isInRange('10'), isTrue);
      expect(formatter.isInRange('5'), isTrue);
      expect(formatter.isInRange('4.99'), isFalse);
      expect(formatter.isInRange('100'), isFalse);
      expect(formatter.isInRange(''), isFalse);
      final exact = DecimalTextInputFormatterWithSpecificLength(minValue: 5, maxValue: 99);
      expect(exact.isInRange('4.999'), isFalse);
      expect(exact.isInRange('5.001'), isTrue);
    });

    test('a maximum still stops the typing', () {
      expect(_type(DecimalTextInputFormatter(maxValue: 50), '51'), '5');
    });
  });

  group('thousands separators', () {
    test('a number longer than an int keeps its digits', () {
      const long = '99 999 999 999 999 999 999';
      final digits = long.replaceAll(' ', '');
      expect(_type(IntegerTextInputSpaceFormatter(), digits), long);
      expect(_type(DecimalTextInputSpaceFormatter(), '$digits.5'), '$long.5');
      expect(_type(DecimalTextInputSpaceFormatterWithSpecificLength(1e30), digits), long);
    });

    test('leading zeros go, a single zero stays', () {
      expect(_type(IntegerTextInputSpaceFormatter(), '007'), '7');
      expect(_type(IntegerTextInputSpaceFormatter(), '0'), '0');
      expect(_type(DecimalTextInputSpaceFormatter(), '0.50'), '0.50');
    });

    test('a suffix stays behind the number', () {
      expect(_type(DecimalTextInputSpaceFormatter(suffix: 'kg'), '1'), '1 kg');
    });
  });
}
