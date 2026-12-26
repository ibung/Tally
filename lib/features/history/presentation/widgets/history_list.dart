import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/history/presentation/widgets/day_card_slice.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/transaction_detail_dialog.dart';
import 'package:tally/shared/widgets/transaction_row.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Transaksi per hari. Hanya baris yang terlihat yang dibangun.
class HistoryList extends ConsumerWidget {
  const HistoryList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(historyItemsProvider);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) => switch (items[index]) {
          final HistoryDay day => _DayHeader(day),
          final HistoryEntry entry => _EntryRow(entry),
        },
      ),
    );
  }
}

class _DayHeader extends ConsumerWidget {
  final HistoryDay day;

  const _DayHeader(this.day);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Label "Hari ini" harus ikut berubah saat hari berganti.
    ref.watch(todayProvider);
    final date = DateFormatter.parseLocalDate(day.localDate);
    final fullDate = DateFormatter.formatDate(date);
    final relative = DateFormatter.formatRelative(date);
    final title =
        relative == fullDate ? DateFormatter.formatFullDay(date).split(',').first : relative;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            flex: 3,
            child: Text.rich(
              TextSpan(
                text: title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: AppTheme.textPrimary(context),
                ),
                children: [
                  TextSpan(
                    text: '  $fullDate',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${day.net > 0 ? '+' : ''}${CurrencyFormatter.format(day.net)}',
                // Hampir semua hari minus, jadi hanya hari yang surplus yang diberi warna.
                style: AppTheme.amount(
                  13,
                  day.net > 0 ? AppTheme.income(context) : AppTheme.textSecondary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryRow extends ConsumerWidget {
  final HistoryEntry entry;

  const _EntryRow(this.entry);

  /// Selalu false: barisnya hilang karena datanya hilang, bukan karena digeser. Dengan begitu
  /// baris yang gagal dihapus kembali ke tempatnya.
  Future<bool> _delete(BuildContext context, WidgetRef ref, TransactionModel tx) async {
    // Diambil sekarang, karena baris ini bisa sudah tidak ada setelah menunggu.
    final notifier = ref.read(transactionsProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await confirmDialog(
      context,
      title: 'Hapus transaksi?',
      message: '${transactionTitle(tx)} sebesar ${CurrencyFormatter.format(tx.amount)} akan dihapus '
          'dan saldo dompet dihitung ulang. Tindakan ini tidak bisa dibatalkan.',
      confirmLabel: 'Hapus',
    );
    if (!confirmed) return false;

    try {
      await notifier.deleteTransaction(tx.id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Gagal menghapus. Coba lagi.')));
      return false;
    }
    // Tunggu daftar barunya, supaya baris yang sudah dihapus tidak sempat bergeser kembali.
    try {
      await container.read(historyTransactionsProvider.future);
    } catch (_) {
      // Kegagalan memuat ulang sudah tampil di layar.
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tx = entry.tx;
    return DayCardSlice(
      isFirst: entry.isFirst,
      isLast: entry.isLast,
      child: Column(
        children: [
          if (!entry.isFirst) const Divider(indent: 70, endIndent: 14),
          Dismissible(
            key: Key('tx_${tx.id}'),
            direction: DismissDirection.endToStart,
            confirmDismiss: (_) => _delete(context, ref, tx),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 24),
              color: AppTheme.tint(context, AppTheme.error(context)),
              child: Icon(Icons.delete_outline_rounded, color: AppTheme.error(context)),
            ),
            child: TransactionRow(tx: tx, onTap: () => showTransactionDetailDialog(context, tx)),
          ),
        ],
      ),
    );
  }
}
