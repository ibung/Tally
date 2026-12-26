import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:tally/core/utils/formatters.dart';

/// Menulis nominal sebagai "Rp 1.250.000" selagi diketik. Kursor tetap di antara angka yang
/// sama, sen dari teks tempelan ("Rp 50.000,00") dibuang, dan angkanya dibatasi
/// [CurrencyFormatter.maxAmount].
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter({this.allowNegative = false});

  final bool allowNegative;

  static final _cents = RegExp(r',\d{0,2}$');
  static final _nonDigit = RegExp(r'\D');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = newValue.text.trimRight().replaceFirst(_cents, '');
    final digits = raw.replaceAll(_nonDigit, '').replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (digits.length > '${CurrencyFormatter.maxAmount}'.length) return oldValue;

    final sign = allowNegative && raw.trimLeft().startsWith('-') ? '-' : '';
    if (digits.isEmpty) return _atEnd(sign);

    final text = sign + CurrencyFormatter.format(int.parse(digits));
    final cursor = newValue.selection.end;
    final digitsAfterCursor = cursor < 0 || cursor >= raw.length
        ? 0
        : math.min(raw.substring(cursor).replaceAll(_nonDigit, '').length, digits.length);
    var offset = text.length;
    for (var passed = 0; passed < digitsAfterCursor; offset--) {
      if (!_nonDigit.hasMatch(text[offset - 1])) passed++;
    }
    // Tepat setelah titik ribuan, tombol hapus hanya membuang titik yang langsung muncul lagi.
    if (text[offset - 1] == '.') offset--;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));
  }

  static TextEditingValue _atEnd(String text) =>
      TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
}
