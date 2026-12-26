import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/swatches.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Total saldo dompet aktif dan sebarannya, dalam warna tiap dompet.
class WalletHeroCard extends StatelessWidget {
  final int total;

  /// Dompet aktif.
  final List<WalletModel> wallets;
  final Map<String, Swatch> swatches;

  const WalletHeroCard({
    super.key,
    required this.total,
    required this.wallets,
    required this.swatches,
  });

  @override
  Widget build(BuildContext context) {
    final filled = [
      for (final w in wallets)
        if (w.currentBalance > 0) w,
    ]..sort((a, b) => b.currentBalance.compareTo(a.currentBalance));

    return HeroCard(
      section: AppSection.wallets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Total Saldo',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: HeroCard.onHero),
          ),
          const SizedBox(height: 6),
          BigAmount(total, size: 36, color: HeroCard.onHero),
          const SizedBox(height: 2),
          const Text(
            'Saldo seluruh dompet aktif saat ini',
            style: TextStyle(fontSize: 12, height: 1.35, color: HeroCard.onHeroSoft),
          ),
          if (filled.length > 1) ...[
            const SizedBox(height: 16),
            _SpreadBar(wallets: filled, swatches: swatches),
          ],
        ],
      ),
    );
  }
}

class _SpreadBar extends StatelessWidget {
  final List<WalletModel> wallets;
  final Map<String, Swatch> swatches;

  const _SpreadBar({required this.wallets, required this.swatches});

  @override
  Widget build(BuildContext context) {
    final amounts = [for (final w in wallets) w.currentBalance];
    final sum = amounts.fold<int>(0, (a, b) => a + b);
    final shares = percentLabels(amounts);
    final parts = [for (final (i, w) in wallets.indexed) '${w.name} ${shares[i]}'];

    return Semantics(
      label: 'Sebaran saldo: ${parts.join(', ')}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final w in wallets)
                Expanded(
                  // Dompet yang isinya sangat sedikit tetap terlihat.
                  flex: math.max(w.currentBalance * 1000 ~/ sum, 15),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    // Latarnya gelap di kedua tema, jadi selalu memakai varian gelap.
                    child: ColoredBox(color: (swatches[w.id] ?? Swatches.neutral).dark),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
