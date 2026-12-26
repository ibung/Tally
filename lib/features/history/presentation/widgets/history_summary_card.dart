import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Uang masuk, uang keluar, dan jumlah transaksi dari daftar yang sedang tampil.
class HistorySummaryCard extends ConsumerWidget {
  const HistorySummaryCard({super.key});

  static final _count = NumberFormat.decimalPattern('id_ID');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(historySummaryProvider);
    final filtered = ref.watch(historyFilterProvider.select((f) => f.hasActiveFilter));
    // Dua kolom terlalu sempit untuk teks besar, jadi nominalnya ditulis per baris.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 12;
    final income = _Flow(
      label: 'Masuk',
      icon: Icons.arrow_downward_rounded,
      amount: summary.totalIncome,
      inline: stacked,
    );
    final expense = _Flow(
      label: 'Keluar',
      icon: Icons.arrow_upward_rounded,
      amount: -summary.totalExpense,
      inline: stacked,
    );

    return HeroCard(
      section: AppSection.history,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  filtered ? 'Hasil filter' : 'Semua transaksi',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: HeroCard.onHero,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: HeroPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${_count.format(summary.count)} Transaksi',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: HeroCard.onHero,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (stacked) ...[
            income,
            const SizedBox(height: 10),
            expense,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: income),
                const SizedBox(width: 16),
                Expanded(child: expense),
              ],
            ),
        ],
      ),
    );
  }
}

class _Flow extends StatelessWidget {
  final String label;
  final IconData icon;

  /// Negatif untuk uang keluar.
  final int amount;

  /// Nominal di sebelah kanan label, bukan di bawahnya.
  final bool inline;

  const _Flow({
    required this.label,
    required this.icon,
    required this.amount,
    required this.inline,
  });

  @override
  Widget build(BuildContext context) {
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: HeroCard.onHero.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: HeroCard.onHero),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: HeroCard.onHeroSoft,
            ),
          ),
        ),
      ],
    );
    final value = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: inline ? Alignment.centerRight : Alignment.centerLeft,
      child: Text(
        '${amount > 0 ? '+' : ''}${CurrencyFormatter.format(amount)}',
        style: AppTheme.amount(20, HeroCard.onHero, weight: FontWeight.w800),
      ),
    );

    if (inline) {
      return Row(
        children: [
          Flexible(flex: 2, child: heading),
          const SizedBox(width: 12),
          Expanded(flex: 3, child: value),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [heading, const SizedBox(height: 6), value],
    );
  }
}
