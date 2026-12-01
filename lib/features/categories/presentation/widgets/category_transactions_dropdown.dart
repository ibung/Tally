import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';

/// Rincian transaksi suatu kategori (tanggal & nominal) yang tampil saat baris
/// kategori pada grafik dibuka. Menampilkan maksimal [categoryDetailPreviewLimit]
/// transaksi terbaru; sisanya dibuka lewat tab Riwayat dengan filter kategori.
class CategoryTransactionsDropdown extends ConsumerWidget {
  final CategoryChartItem item;

  const CategoryTransactionsDropdown({super.key, required this.item});

  static final _dayFormatter = DateFormat('EEE, d MMM', 'id_ID');

  void _openHistory(BuildContext context, WidgetRef ref) {
    final range = ref.read(categoryChartPeriodProvider).range(DateTime.now());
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
  Widget build(BuildContext context, WidgetRef ref) {
    final txAsync = ref.watch(categoryTransactionsProvider(item.categoryId));

    return txAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppTheme.textSecondary(context),
            ),
          ),
        ),
      ),
      error: (err, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          'Gagal memuat transaksi: $err',
          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context)),
        ),
      ),
      data: (transactions) {
        final hiddenCount = item.transactionCount - transactions.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Divider(height: 20, color: AppTheme.border(context)),
            for (final tx in transactions) _TransactionLine(tx: tx, dayFormatter: _dayFormatter),
            if (hiddenCount > 0)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _openHistory(context, ref),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right_rounded, size: 16),
                  label: Text('Lihat semua ${item.transactionCount} transaksi'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary(context),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TransactionLine extends StatelessWidget {
  final TransactionModel tx;
  final DateFormat dayFormatter;

  const _TransactionLine({required this.tx, required this.dayFormatter});

  @override
  Widget build(BuildContext context) {
    final note = tx.note?.trim();
    final subtitle = [
      if (tx.walletName != null) tx.walletName!,
      DateFormatter.formatTime(tx.occurredAt),
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              dayFormatter.format(DateFormatter.parseLocalDate(tx.localDate)),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary(context),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (note == null || note.isEmpty) ? 'Tanpa catatan' : note,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 10, color: AppTheme.textMuted(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            CurrencyFormatter.format(tx.amount),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}
