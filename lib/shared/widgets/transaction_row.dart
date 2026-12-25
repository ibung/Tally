import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Judul transaksi yang sama di semua layar.
String transactionTitle(TransactionModel tx) {
  if (tx.isCorrection) return TransactionModel.correctionNote;
  return switch (tx.type) {
    TransactionType.transfer => '${tx.sourceWalletName ?? 'Dompet terhapus'} → '
        '${tx.destinationWalletName ?? 'Dompet terhapus'}',
    TransactionType.income => tx.categoryName ?? 'Pemasukan',
    TransactionType.expense => tx.categoryName ?? 'Pengeluaran',
  };
}

/// "diedit 14:30", atau dengan tanggal jika diedit di hari lain.
String editedLabel(TransactionModel tx) {
  final sameDay = DateFormatter.toLocalDate(tx.updatedAt) == tx.localDate;
  return 'diedit ${sameDay ? DateFormatter.formatTime(tx.updatedAt) : DateFormatter.formatDateTime(tx.updatedAt)}';
}

/// Satu baris transaksi di dalam [AppCard]. Baris tidak punya latar sendiri: beberapa baris
/// dalam satu hari berada di satu kartu.
class TransactionRow extends ConsumerWidget {
  final TransactionModel tx;
  final VoidCallback? onTap;

  /// Untuk daftar yang tidak dikelompokkan per hari.
  final bool showDate;

  const TransactionRow({super.key, required this.tx, this.onTap, this.showDate = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = transactionVisual(context, tx, ref.watch(categorySwatchesProvider));
    final soft = TextStyle(fontSize: 12, color: AppTheme.textSecondary(context));
    final note = tx.isCorrection ? null : tx.note;
    final details = [
      if (tx.type != TransactionType.transfer && tx.walletName != null) tx.walletName!,
      showDate ? DateFormatter.formatDateTime(tx.occurredAt) : DateFormatter.formatTime(tx.occurredAt),
      if (tx.isEdited) editedLabel(tx),
    ];

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              IconTile(icon: visual.icon, color: visual.color, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      transactionTitle(tx),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(details.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
                    if (note != null && note.isNotEmpty)
                      Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
                    if (tx.budgetName != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: TagChip(
                          tx.budgetName!,
                          color: ref.watch(budgetSwatchesProvider).colorOf(context, tx.budgetId),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.44),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    signedAmount(tx, CurrencyFormatter.format(tx.amount)),
                    style: AppTheme.amount(14.5, transactionAmountColor(context, tx)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
