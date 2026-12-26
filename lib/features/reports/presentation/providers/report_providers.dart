import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/services/report_pdf_service.dart';
import 'package:tally/core/theme/swatches.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/providers/today_provider.dart';

final reportPeriodProvider = StateProvider.autoDispose<ReportPeriod>((ref) {
  return ReportPeriod.thisMonth(ref.read(todayProvider));
});

final reportDataProvider = FutureProvider.autoDispose<ReportData>((ref) async {
  ref.watch(transactionsVersionProvider);
  final period = ref.watch(reportPeriodProvider);
  final previous = period.previous;
  final repo = ref.read(transactionRepositoryProvider);

  final results = await Future.wait([
    repo.getAll(startDate: period.startKey, endDate: period.endKey),
    repo.getAll(startDate: previous.startKey, endDate: previous.endKey),
  ]);

  return ReportData.compute(
    period: period,
    transactions: results[0],
    previousTransactions: results[1],
    generatedAt: DateTime.now(),
  );
});

typedef ReportPdfBuilder = Future<Uint8List> Function(
  ReportData data, {
  required bool includeDetails,
  required Map<String, Swatch> categorySwatches,
});

/// Pembuat PDF, bisa diganti di test.
final reportPdfBuilderProvider = Provider<ReportPdfBuilder>((ref) => ReportPdfService.generate);
