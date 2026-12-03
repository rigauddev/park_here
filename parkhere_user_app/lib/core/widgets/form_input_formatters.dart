import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared Brazilian form masks. APIs must still receive and validate digits.
class BrazilianInputFormatters {
  static final cpf = _DigitsMaskFormatter('000.000.000-00');
  static final cnpj = _DigitsMaskFormatter('00.000.000/0000-00');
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

class CountryPhoneField extends StatefulWidget {
  final TextEditingController controller;
  final String labelText;
  final bool required;
  final String? errorText;
  final String? helperText;
  final String? Function(String?)? validator;
  final bool isDense;
  final bool enabled;
  final String initialCountryCode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onCountryCodeChanged;
  const CountryPhoneField({
    super.key,
    required this.controller,
    required this.labelText,
    this.required = false,
    this.errorText,
    this.helperText,
    this.validator,
    this.isDense = false,
    this.enabled = true,
    this.initialCountryCode = '+55',
    this.onCountryCodeChanged,
    this.onChanged,
  });

  @override
  State<CountryPhoneField> createState() => _CountryPhoneFieldState();
}

class _CountryPhoneFieldState extends State<CountryPhoneField> {
  static const _countries = <({String name, String code, String flag})>[
    (name: 'Brasil', code: '+55', flag: '🇧🇷'),
    (name: 'Argentina', code: '+54', flag: '🇦🇷'),
    (name: 'Chile', code: '+56', flag: '🇨🇱'),
    (name: 'Estados Unidos', code: '+1', flag: '🇺🇸'),
  ];
  late ({String name, String code, String flag}) _country;

  @override
  void initState() {
    super.initState();
    _country = _countries.firstWhere(
      (country) => country.code == widget.initialCountryCode,
      orElse: () => _countries.first,
    );
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    enabled: widget.enabled,
    controller: widget.controller,
    keyboardType: TextInputType.phone,
    inputFormatters: [
      _country.code == '+55'
          ? BrazilianInputFormatters.phoneBr
          : FilteringTextInputFormatter.digitsOnly,
    ],
    validator: (value) {
      final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
      if (widget.required && digits.isEmpty) return 'Informe um telefone';
      if (digits.isNotEmpty && (digits.length < 8 || digits.length > 13)) {
        return 'Informe um telefone válido';
      }
      return widget.validator?.call(value);
    },
    decoration: InputDecoration(
      labelText: widget.labelText,
      errorText: widget.errorText,
      helperText: widget.helperText,
      isDense: widget.isDense,
      prefixIconConstraints: const BoxConstraints(minWidth: 94),
      prefixIcon: DropdownButtonHideUnderline(
        child: DropdownButton<({String name, String code, String flag})>(
          value: _country,
          isDense: true,
          items: [
            for (final country in _countries)
              DropdownMenuItem(
                value: country,
                child: Text('${country.flag} ${country.code}'),
              ),
          ],
          onChanged: (country) {
            if (country != null) {
              setState(() {
                _country = country;
                widget.controller.clear();
              });
              widget.onCountryCodeChanged?.call(country.code);
            }
          },
        ),
      ),
    ),
    onChanged: widget.onChanged,
  );
}
