import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/amount_change.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Periode laporan dan selisih uang masuk dengan uang keluar.
class ReportHero extends StatelessWidget {
  final ReportData data;

  const ReportHero({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    const soft = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: HeroCard.onHeroSoft);
    return HeroCard(
      section: AppSection.home,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded, size: 18, color: HeroCard.onHero),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  data.period.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: HeroCard.onHero,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Selisih', style: soft),
          BigAmount(data.net, size: 36, color: HeroCard.onHero),
          const SizedBox(height: 2),
          Text(
            switch (data.net) {
              0 => 'Pemasukan dan pengeluaran sama besar',
              > 0 => 'Pemasukan lebih besar dari pengeluaran',
              _ => 'Pengeluaran lebih besar dari pemasukan',
            },
            style: soft,
          ),
        ],
      ),
    );
  }
}

/// Uang masuk dan keluar beserta perubahannya dari periode sebelumnya.
class ReportCashFlowCard extends StatelessWidget {
  final ReportData data;

  const ReportCashFlowCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final income = _Flow(
      label: 'Pemasukan',
      icon: Icons.arrow_downward_rounded,
      color: AppTheme.income(context),
      amount: data.totalIncome,
      change: data.changeOf(data.totalIncome, data.previousIncome),
      goodDirection: 1,
    );
    final expense = _Flow(
      label: 'Pengeluaran',
      icon: Icons.arrow_upward_rounded,
      color: AppTheme.expense(context),
      amount: data.totalExpense,
      change: data.changeOf(data.totalExpense, data.previousExpense),
      goodDirection: -1,
    );
    final previous = data.previousPeriod.label;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Dua kolom terlalu sempit untuk teks besar.
          if (MediaQuery.textScalerOf(context).scale(10) > 12) ...[
            income,
            const SizedBox(height: 16),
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
          const Divider(height: 25),
          Text(
            data.hasPrevious
                ? 'Dibandingkan dengan $previous'
                : 'Belum ada transaksi di $previous, jadi belum ada pembandingnya.',
            style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textSecondary(context)),
          ),
        ],
      ),
    );
  }
}

class _Flow extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final int amount;
  final AmountChange change;

  /// Arah perubahan yang menguntungkan: pemasukan naik (1), pengeluaran turun (-1).
  final int goodDirection;

  const _Flow({
    required this.label,
    required this.icon,
    required this.color,
    required this.amount,
    required this.change,
    required this.goodDirection,
  });

  @override
  Widget build(BuildContext context) {
    final direction = change.direction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconTile(icon: icon, color: color, size: 34),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            CurrencyFormatter.format(amount),
            style: AppTheme.amount(
              18,
              amount == 0 ? AppTheme.textSecondary(context) : color,
              weight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 6),
        TagChip(
          change.sentence,
          icon: switch (direction) {
            1 => Icons.trending_up_rounded,
            -1 => Icons.trending_down_rounded,
            _ => null,
          },
          color: direction == null || direction == 0
              ? null
              : direction == goodDirection
                  ? AppTheme.income(context)
                  : AppTheme.expense(context),
        ),
      ],
    );
  }
}
