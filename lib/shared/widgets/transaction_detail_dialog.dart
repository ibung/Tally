import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/transaction_row.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Dialog detail transaksi dengan tombol Hapus dan Edit. [icon] tidak dipakai lagi: ikon dan
/// warnanya dari [transactionVisual].
Future<void> showTransactionDetailDialog(
  BuildContext context,
  TransactionModel tx, [
  IconData? icon,
]) async {
  final edit = await showDialog<bool>(
    context: context,
    builder: (_) => _TransactionDetailDialog(tx: tx),
  );
  // Form dibuka dari layar pemanggil, bukan dari dialog yang sedang ditutup.
  if (edit == true && context.mounted) {
    await TransactionFormSheet.show(context, transaction: tx);
  }
}

class _TransactionDetailDialog extends ConsumerWidget {
  final TransactionModel tx;

  const _TransactionDetailDialog({required this.tx});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmDialog(
      context,
      title: 'Hapus transaksi?',
      message: '${transactionTitle(tx)} sebesar ${CurrencyFormatter.format(tx.amount)} akan dihapus '
          'dan saldo dompet dihitung ulang. Tindakan ini tidak bisa dibatalkan.',
      confirmLabel: 'Hapus',
    );
    if (!confirmed || !context.mounted) return;

    final notifier = ref.read(transactionsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    try {
      await notifier.deleteTransaction(tx.id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Gagal menghapus. Coba lagi.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(tx: tx),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                  child: _Details(tx: tx),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AppTheme.error(context)),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Hapus'),
                        onPressed: () => _delete(context, ref),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: const Text('Edit'),
                        onPressed: () => Navigator.pop(context, true),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// Pita berwarna kategori: ikon, judul, jenis, dan nominal besar.
class _Header extends ConsumerWidget {
  final TransactionModel tx;

  const _Header({required this.tx});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = transactionVisual(context, tx, ref.watch(categorySwatchesProvider));
    final amountColor = transactionAmountColor(context, tx);
    final strength = AppTheme.isDark(context) ? 0.34 : 0.22;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 10, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            visual.color.withValues(alpha: strength),
            visual.color.withValues(alpha: strength * 0.35),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: visual.icon, color: visual.color, size: 50, filled: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      transactionTitle(tx),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 5),
                    TagChip(tx.type.label, color: amountColor),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Tutup',
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                signedAmount(tx, CurrencyFormatter.format(tx.amount)),
                style: AppTheme.amount(34, amountColor, weight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Details extends ConsumerWidget {
  final TransactionModel tx;

  const _Details({required this.tx});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletsProvider).valueOrNull ?? const [];
    final walletColors = ref.watch(walletSwatchesProvider);
    final soft = AppTheme.textSecondary(context);

    _DetailRow wallet(String label, String? id, String? name) => _DetailRow(
          icon: Visuals.walletIcon(wallets.where((w) => w.id == id).firstOrNull?.type ?? 'other'),
          color: walletColors.colorOf(context, id),
          label: label,
          value: name ?? 'Dompet terhapus',
        );

    return Column(
      children: [
        _DetailRow(
          icon: Icons.calendar_today_rounded,
          color: soft,
          label: 'Waktu Transaksi',
          value: '${DateFormatter.formatFullDay(tx.occurredAt)}, ${DateFormatter.formatTime(tx.occurredAt)}',
        ),
        if (tx.type == TransactionType.transfer) ...[
          wallet('Dompet Asal', tx.sourceWalletId, tx.sourceWalletName),
          wallet('Dompet Tujuan', tx.destinationWalletId, tx.destinationWalletName),
        ] else
          wallet('Dompet', tx.walletId, tx.walletName),
        if (tx.categoryName != null)
          _DetailRow(
            icon: CategoryIconHelper.getIcon(tx.categoryIcon),
            color: ref.watch(categorySwatchesProvider).colorOf(context, tx.categoryId),
            label: 'Kategori',
            value: tx.categoryName!,
          ),
        if (tx.budgetName != null)
          _DetailRow(
            icon: Visuals.budget(tx.budgetName!).icon,
            color: ref.watch(budgetSwatchesProvider).colorOf(context, tx.budgetId),
            label: 'Kuota',
            value: tx.budgetName!,
          ),
        if (!tx.isCorrection && tx.note != null && tx.note!.isNotEmpty)
          _DetailRow(icon: Icons.notes_rounded, color: soft, label: 'Catatan', value: tx.note!),
        if (tx.isEdited)
          _DetailRow(
            icon: Icons.history_rounded,
            color: soft,
            label: 'Terakhir diedit',
            value: DateFormatter.formatDateTime(tx.updatedAt),
          ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: icon, color: color, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context))),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
