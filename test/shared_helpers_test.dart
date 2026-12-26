import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/core/utils/rupiah_input_formatter.dart';
import 'package:tally/shared/providers/today_provider.dart';

TextEditingValue _value(String text, [int? cursor]) =>
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length));

void main() {
  group('RupiahInputFormatter', () {
    const formatter = RupiahInputFormatter();

    test('memberi titik ribuan dan menjaga kursor saat menyisipkan di tengah', () {
      // Rp 1.500 dengan angka 9 disisipkan setelah angka 1
      final result = formatter.formatEditUpdate(_value('Rp 1.500', 4), _value('Rp 19.500', 5));
      expect(result.text, 'Rp 19.500');
      expect(result.selection.baseOffset, 5);
    });

    test('menempel "Rp 50.000,00" menjadi Rp 50.000', () {
      expect(formatter.formatEditUpdate(_value(''), _value('Rp 50.000,00')).text, 'Rp 50.000');
    });

    test('angka ke-13 ditolak, isian tidak hilang', () {
      final before = _value('Rp 999.999.999.999');
      expect(formatter.formatEditUpdate(before, _value('Rp 999.999.999.9999')).text, 'Rp 999.999.999.999');
    });

    test('minus hanya diterima jika diizinkan', () {
      expect(formatter.formatEditUpdate(_value(''), _value('-5000')).text, 'Rp 5.000');
      expect(
        const RupiahInputFormatter(allowNegative: true).formatEditUpdate(_value(''), _value('-5000')).text,
        '-Rp 5.000',
      );
    });
  });

  group('percentLabels', () {
    double sum(List<String> labels) => labels
        .map((l) => double.parse(l.replaceAll('%', '').replaceAll('<', '').replaceAll(',', '.')))
        .fold(0, (a, b) => a + b);

    test('tiga bagian sama besar tetap berjumlah 100%', () {
      expect(sum(percentLabels([1, 1, 1])), closeTo(100, 0.001));
    });

    test('bagian yang sangat kecil tidak ditulis 0%', () {
      expect(percentLabels([1000000, 1]).last, '<0,1%');
    });

    test('daftar kosong dan total nol aman', () {
      expect(percentLabels([]), isEmpty);
      expect(percentLabels([0, 0]), hasLength(2));
    });
  });

  test('tanggal terpilih mengikuti hari ini hanya selama pengguna tidak memilih tanggal lain', () {
    final selected = selectedDateProvider();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(selected, (_, __) {});

    final today = container.read(todayProvider);
    expect(container.read(selected), today);

    container.read(selected.notifier).state = DateTime(2026, 1, 5);
    container.read(todayProvider.notifier).refresh();
    expect(container.read(selected), DateTime(2026, 1, 5));
  });
}
