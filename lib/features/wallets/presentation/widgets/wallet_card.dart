import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/widgets/ui.dart';

const walletTypeLabels = {
  'cash': 'Tunai',
  'bank': 'Rekening Bank',
  'e-wallet': 'E-Wallet',
  'other': 'Lainnya',
};

String walletTypeLabel(String type) => walletTypeLabels[type] ?? 'Lainnya';

/// Satu dompet aktif sebagai kartu kecil bernuansa warnanya sendiri.
class WalletCard extends StatelessWidget {
  final WalletModel wallet;
  final Color color;
  final VoidCallback onTap;

  const WalletCard({super.key, required this.wallet, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final negative = wallet.currentBalance < 0;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      color: Color.alphaBlend(AppTheme.tint(context, color), AppTheme.cardBg(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // Dua kartu sebaris sama tinggi; saldonya tetap sejajar walau panjang namanya berbeda.
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconTile(
                    icon: Visuals.walletIcon(wallet.type),
                    color: color,
                    size: 40,
                    filled: true,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: negative
                          ? TagChip('Minus', color: AppTheme.expense(context))
                          : const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.more_vert_rounded, size: 18, color: AppTheme.textSecondary(context)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                wallet.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
              Text(
                walletTypeLabel(wallet.type),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
              ),
              const SizedBox(height: 10),
            ],
          ),
          _Balance(
            wallet.currentBalance,
            size: 18,
            color: negative ? AppTheme.expense(context) : AppTheme.textPrimary(context),
            alignment: Alignment.centerLeft,
          ),
        ],
      ),
    );
  }
}

/// Satu dompet di arsip: baris tenang di dalam [AppCard] bersama.
class ArchivedWalletRow extends StatelessWidget {
  final WalletModel wallet;
  final Color color;
  final VoidCallback onTap;

  const ArchivedWalletRow({
    super.key,
    required this.wallet,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final soft = AppTheme.textSecondary(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Opacity(
                opacity: 0.55,
                child: IconTile(icon: Visuals.walletIcon(wallet.type), color: color, size: 44),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wallet.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: soft),
                    ),
                    Text(
                      walletTypeLabel(wallet.type),
                      style: TextStyle(fontSize: 12.5, color: soft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.36),
                child: _Balance(
                  wallet.currentBalance,
                  size: 14.5,
                  color: wallet.currentBalance < 0 ? AppTheme.expense(context) : soft,
                  alignment: Alignment.centerRight,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.more_vert_rounded, size: 18, color: soft),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saldo satu baris yang mengecil kalau tempatnya sempit.
class _Balance extends StatelessWidget {
  final int value;
  final double size;
  final Color color;
  final Alignment alignment;

  const _Balance(this.value, {required this.size, required this.color, required this.alignment});

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(
          CurrencyFormatter.format(value),
          maxLines: 1,
          style: AppTheme.amount(size, color, weight: FontWeight.w800),
        ),
      );
}
