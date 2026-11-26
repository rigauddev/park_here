import 'package:flutter/services.dart';

/// Shared Brazilian form masks. APIs must still receive and validate digits.
class BrazilianInputFormatters {
  static final cpf = _DigitsMaskFormatter('000.000.000-00');
  static final date = _DigitsMaskFormatter('00/00/0000');
  static final phoneBr = _DigitsMaskFormatter('(00) 00000-0000');
}

class _DigitsMaskFormatter extends TextInputFormatter {
  final String _mask;
  const _DigitsMaskFormatter(this._mask);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final output = StringBuffer();
    var digitIndex = 0;
    for (final char in _mask.split('')) {
      if (char == '0') {
        if (digitIndex >= digits.length) break;
        output.write(digits[digitIndex++]);
      } else {
        if (digitIndex >= digits.length) break;
        output.write(char);
      }
    }
    final text = output.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
