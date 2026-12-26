// Alat bantu: menulis contoh PDF laporan, diunggah bersama foto layar.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/services/report_pdf_service.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/models/transaction_model.dart';

const _out = String.fromEnvironment('OUT');

ByteData _font(String name) => ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

void main() {
  test('contoh PDF laporan', () async {
    await initializeDateFormatting('id_ID');
    const names = ['Kos', 'Makanan & Minuman', 'Transportasi', 'Belanja', 'Perawatan diri dan kesehatan keluarga'];
    List<TransactionModel> month(int month, int factor) => [
          for (var i = 0; i < 75; i++)
            () {
              final at = DateTime(2026, month, 1 + i % 26, 8 + i % 12, i % 60);
              final income = i % 25 == 0;
              return TransactionModel(
                id: '$month-$i',
                type: income ? TransactionType.income : TransactionType.expense,
                amount: income ? 2500000 : (12000 + (i * 7919) % 90000) * factor ~/ 10,
                categoryId: income ? 'gaji' : 'c${i % names.length}',
                categoryName: income ? 'Gaji' : names[i % names.length],
                walletId: 'w${i % 2}',
                walletName: i.isEven ? 'BCA' : 'GoPay',
                occurredAt: at,
                localDate: DateFormatter.toLocalDate(at),
                note: i % 9 == 0 ? 'Belanja bulanan bareng keluarga di pasar, termasuk beras dan minyak goreng' : 'Catatan $i',
                createdAt: at,
                updatedAt: at,
              );
            }(),
        ];
    // ignore: invalid_use_of_visible_for_testing_member
    final bytes = await ReportPdfService.build(
      ReportData.compute(
        period: ReportPeriod(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 26)),
        transactions: month(12, 11),
        previousTransactions: month(11, 10),
        generatedAt: DateTime(2026, 12, 26, 14, 30),
      ),
      regularFont: _font('Roboto-Regular.ttf'),
      boldFont: _font('Roboto-Bold.ttf'),
      includeDetails: true,
    );
    Directory(_out).createSync(recursive: true);
    File('$_out/laporan.pdf').writeAsBytesSync(bytes);
  });
}
