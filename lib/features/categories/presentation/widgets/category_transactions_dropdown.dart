import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/transaction_detail_dialog.dart';
import 'package:tally/shared/widgets/transaction_row.dart';

/// Transaksi terbaru suatu kategori, tampil saat baris kategorinya dibuka. Paling banyak
/// [categoryDetailPreviewLimit]; sisanya dibuka lewat Riwayat dengan filter yang sama.
class CategoryTransactionsDropdown extends ConsumerWidget {
  final CategoryChartItem item;

  const CategoryTransactionsDropdown({super.key, required this.item});

  void _openHistory(BuildContext context, WidgetRef ref) {
    final range = ref.read(categoryChartPeriodProvider).range(ref.read(todayProvider));
    ref.read(historyFilterProvider.notifier).state = HistoryFilterState(
      type: item.type == CategoryType.expense ? TransactionType.expense : TransactionType.income,
      categoryId: item.categoryId,
      categoryName: item.categoryName,
      startDate: range.start,
      endDate: range.end,
    );
    context.go('/history');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(categoryTransactionsProvider(item.categoryId)).when(
            skipLoadingOnReload: true,
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
            error: (_, __) => Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Transaksi gagal dimuat',
                      style: TextStyle(fontSize: 13, color: AppTheme.textPrimary(context)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(categoryTransactionsProvider(item.categoryId)),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
            data: (transactions) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final tx in transactions)
                  TransactionRow(
                    key: ValueKey(tx.id),
                    tx: tx,
                    showDate: true,
                    onTap: () => showTransactionDetailDialog(context, tx),
                  ),
                if (item.transactionCount > transactions.length)
                  TextButton(
                    onPressed: () => _openHistory(context, ref),
                    child: Text(
                      'Lihat semua ${item.transactionCount} transaksi',
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(height: 4),
              ],
            ),
          );
}
