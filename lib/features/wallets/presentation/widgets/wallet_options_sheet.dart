import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_card.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/widgets/ui.dart';

enum WalletAction { edit, toggleArchive, delete }

/// Menu satu dompet. Hanya mengembalikan pilihan; layar yang menjalankannya.
class WalletOptionsSheet extends StatelessWidget {
  final WalletModel wallet;
  final Color color;

  const WalletOptionsSheet({super.key, required this.wallet, required this.color});

  static Future<WalletAction?> show(
    BuildContext context, {
    required WalletModel wallet,
    required Color color,
  }) =>
      showAppSheet<WalletAction>(
        context,
        builder: (_) => WalletOptionsSheet(wallet: wallet, color: color),
      );

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: wallet.name,
        subtitle:
            '${walletTypeLabel(wallet.type)} · ${CurrencyFormatter.format(wallet.currentBalance)}',
        icon: Visuals.walletIcon(wallet.type),
        color: color,
        child: Column(
          children: [
            _Option(
              action: WalletAction.edit,
              icon: Icons.edit_rounded,
              color: AppTheme.accent(context),
              title: 'Edit Dompet',
              subtitle: 'Ubah nama, jenis, atau saldonya',
            ),
            if (wallet.isArchived)
              _Option(
                action: WalletAction.toggleArchive,
                icon: Icons.unarchive_rounded,
                color: AppTheme.income(context),
                title: 'Pulihkan Dompet',
                subtitle: 'Pakai lagi dan hitung saldonya di total',
              )
            else
              _Option(
                action: WalletAction.toggleArchive,
                icon: Icons.archive_rounded,
                color: AppTheme.warning(context),
                title: 'Arsipkan Dompet',
                subtitle: 'Sembunyikan tanpa menghapus riwayatnya',
              ),
            _Option(
              action: WalletAction.delete,
              icon: Icons.delete_rounded,
              color: AppTheme.error(context),
              title: 'Hapus Dompet',
              subtitle: 'Transaksi di dompet ini ikut terhapus',
            ),
          ],
        ),
      );
}

class _Option extends StatelessWidget {
  final WalletAction action;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  const _Option({
    required this.action,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: IconTile(icon: icon, color: color, size: 42),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: action == WalletAction.delete ? color : AppTheme.textPrimary(context),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
        ),
        onTap: () => Navigator.pop(context, action),
      );
}
