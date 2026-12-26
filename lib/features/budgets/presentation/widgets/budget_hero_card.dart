import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/ui.dart';

const _softText = TextStyle(fontSize: 12, height: 1.4, color: HeroCard.onHeroSoft);

/// Rencana kuota satu bulan kalender: total, yang sudah terpakai, dan sisanya.
class BudgetHeroCard extends ConsumerWidget {
  final BudgetMonthSummary summary;

  /// Periode yang sedang difilter. Null = semua kuota.
  final BudgetPeriod? period;
  final DateTime month;

  const BudgetHeroCard({
    super.key,
    required this.summary,
    required this.period,
    required this.month,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final isCurrentMonth = month.year == today.year && month.month == today.month;
    final title = switch (period) {
      null => 'Rencana kuota',
      BudgetPeriod.daily => 'Kuota harian',
      BudgetPeriod.monthly => 'Kuota bulanan',
    };
    final over = summary.remaining < 0;

    return HeroCard(
      section: AppSection.budgets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$title · ${DateFormatter.formatMonthYear(month)}',
            style: _softText.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          BigAmount(summary.totalLimit, color: HeroCard.onHero),
          const SizedBox(height: 14),
          ProgressBar(
            value: summary.totalLimit > 0
                ? summary.totalSpent / summary.totalLimit
                : (over ? 1 : 0),
            color: HeroCard.onHero,
            track: HeroCard.onHero.withValues(alpha: 0.24),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Figure(label: 'Terpakai', amount: summary.totalSpent)),
              const SizedBox(width: 12),
              Expanded(
                child: _Figure(
                  label: over ? 'Lebih dari rencana' : 'Tabungan/Sisa',
                  amount: summary.remaining.abs(),
                  icon: over ? Icons.warning_rounded : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Kelebihan kuota diambil dari Tabungan/Sisa. Dihitung ulang tiap tanggal 1.',
            style: _softText,
          ),
          // Perkiraan memakai semua kuota di bulan berjalan, jadi tidak cocok untuk tampilan lain.
          if (period == null && isCurrentMonth) ...[
            const SizedBox(height: 14),
            const _MonthEndEstimate(),
          ],
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final int amount;
  final IconData? icon;

  const _Figure({required this.label, required this.amount, this.icon});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: HeroCard.onHero),
                const SizedBox(width: 4),
              ],
              Flexible(child: Text(label, style: _softText)),
            ],
          ),
          BigAmount(amount, size: 17, color: HeroCard.onHero),
        ],
      );
}

/// Perkiraan uang tersisa di akhir bulan bila seluruh kuota terpakai sesuai rencana.
class _MonthEndEstimate extends ConsumerWidget {
  const _MonthEndEstimate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estimate = ref.watch(budgetMonthEndEstimateProvider);
    // Bulan berjalan, bukan ringkasan tanggal yang sedang dibuka: angkanya harus sama dengan
    // yang dipakai perkiraan di atas.
    final current = ref.watch(currentMonthBudgetSummaryProvider);
    final pending = current.valueOrNull?.pendingPlan;
    final failed = current.hasError || ref.watch(walletsProvider).hasError;

    return HeroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Perkiraan sisa uang akhir bulan',
            style: _softText.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          if (estimate != null)
            BigAmount(estimate, size: 21, color: HeroCard.onHero)
          else
            Text(
              failed ? 'Gagal dihitung' : 'Menghitung…',
              style: AppTheme.amount(21, HeroCard.onHeroSoft),
            ),
          const SizedBox(height: 4),
          Text(
            'Saldo hari ini, ditambah transaksi yang sudah dicatat untuk sisa bulan ini, dikurangi '
            'kuota yang belum terpakai${pending == null ? '' : ' (${CurrencyFormatter.format(pending)})'}.',
            style: _softText,
          ),
        ],
      ),
    );
  }
}
