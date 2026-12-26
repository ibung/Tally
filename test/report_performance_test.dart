// Laporan dengan ribuan transaksi: mencetak waktu menghitung dan menyusun PDF. Batas waktunya
// longgar karena mesin tes jauh berbeda dari HP.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/services/report_pdf_service.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/models/transaction_model.dart';

const _total = 5000;

ByteData _font(String name) =>
    ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('5.000 transaksi: hitung laporan dan susun PDF dengan rincian', () async {
    final period = ReportPeriod(start: DateTime(2026, 1, 1), end: DateTime(2026, 12, 31));
    final transactions = [
      for (var i = 0; i < _total; i++)
        () {
          final at = DateTime(2026, 1, 1 + i % 360, 12, i % 60);
          return TransactionModel(
            id: 't$i',
            type: i % 10 == 0 ? TransactionType.income : TransactionType.expense,
            amount: 1000 + i,
            categoryId: 'c${i % 12}',
            categoryName: 'Kategori ${i % 12}',
            walletId: 'w${i % 4}',
            walletName: 'Dompet ${i % 4}',
            occurredAt: at,
            localDate: DateFormatter.toLocalDate(at),
            note: 'catatan $i',
            createdAt: at,
            updatedAt: at,
          );
        }(),
    ];

    final compute = Stopwatch()..start();
    final data = ReportData.compute(
      period: period,
      transactions: transactions,
      previousTransactions: transactions,
      generatedAt: DateTime(2026, 12, 31),
    );
    compute.stop();
    expect(
      [...data.expenseCategories, ...data.incomeCategories].fold<int>(0, (n, l) => n + l.count),
      _total,
    );

    final pdf = Stopwatch()..start();
    final bytes = await ReportPdfService.build(
      data,
      regularFont: _font('Roboto-Regular.ttf'),
      boldFont: _font('Roboto-Bold.ttf'),
      includeDetails: true,
    );
    pdf.stop();
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

    debugPrint('LAPORAN $_total transaksi: hitung ${compute.elapsedMilliseconds} ms, '
        'PDF ${pdf.elapsedMilliseconds} ms (${(bytes.length / 1024).round()} KB)');
    expect(compute.elapsed, lessThan(const Duration(seconds: 2)));
    expect(pdf.elapsed, lessThan(const Duration(seconds: 60)));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
