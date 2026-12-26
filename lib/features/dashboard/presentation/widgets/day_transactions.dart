import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/dashboard/presentation/widgets/load_error.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/transaction_detail_dialog.dart';
import 'package:tally/shared/widgets/transaction_row.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Transaksi pada hari yang sedang dibuka, semuanya di satu kartu.
class DayTransactions extends ConsumerWidget {
  const DayTransactions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(transactionsProvider).when(
        skipLoadingOnReload: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
        ),
        error: (_, __) => const LoadErrorCard('Transaksi gagal dimuat'),
        data: (transactions) => transactions.isEmpty
            ? const _EmptyDay()
            : AppCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final (i, tx) in transactions.indexed) ...[
                      if (i > 0) const Divider(indent: 70, endIndent: 14),
                      TransactionRow(
                        key: ValueKey(tx.id),
                        tx: tx,
                        onTap: () => _showDetail(context, ref, tx),
                      ),
                    ],
                  ],
                ),
              ),
      );

  void _showDetail(BuildContext context, WidgetRef ref, TransactionModel tx) {
    final visual = transactionVisual(context, tx, ref.read(categorySwatchesProvider));
    showTransactionDetailDialog(context, tx, visual.icon);
  }
}

class _EmptyDay extends ConsumerWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = ref.watch(selectedTransactionDateProvider);
    final isToday = DateUtils.isSameDay(date, ref.watch(todayProvider));
    return AppCard(
      padding: EdgeInsets.zero,
      child: SizedBox(
        width: double.infinity,
        child: EmptyState(
          icon: Icons.receipt_long_rounded,
          title: 'Belum ada transaksi',
          message: isToday
              ? 'Catat uang masuk atau keluarmu hari ini di sini.'
              : 'Tidak ada catatan pada ${DateFormatter.formatDate(date)}.',
          actionLabel: 'Tambah transaksi',
          onAction: () => TransactionFormSheet.show(context, date: date),
        ),
      ),
    );
  }
}
