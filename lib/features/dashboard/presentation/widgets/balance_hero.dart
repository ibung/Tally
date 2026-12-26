import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/dashboard/presentation/widgets/load_error.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Total saldo dompet aktif dan perkiraan sisa uang di akhir bulan berjalan. Selalu kondisi
/// hari ini, tidak mengikuti tanggal yang sedang dibuka.
class BalanceHero extends ConsumerWidget {
  const BalanceHero({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletsProvider);
    final total = ref.watch(totalActiveBalanceProvider);

    return HeroCard(
      section: AppSection.home,
      padding: const EdgeInsets.all(20),
      child: wallets.when(
        skipLoadingOnReload: true,
        loading: () => const _Figures(total: null),
        error: (_, __) => const _Failed(),
        data: (_) => _Figures(total: total),
      ),
    );
  }
}

class _Figures extends ConsumerWidget {
  final int? total;

  const _Figures({required this.total});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const soft = TextStyle(fontSize: 12, height: 1.35, color: HeroCard.onHeroSoft);
    final month = DateFormatter.formatMonthYear(ref.watch(todayProvider));
    final failed = ref.watch(currentMonthBudgetSummaryProvider).hasError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Expanded(
              child: Text(
                'Total Saldo',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: HeroCard.onHero),
              ),
            ),
            HeroPanel(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                'Per hari ini',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HeroCard.onHero),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Amount(total, size: 36, pending: 'Memuat...'),
        const SizedBox(height: 2),
        const Text('Saldo seluruh dompet aktif saat ini', style: soft),
        const SizedBox(height: 16),
        HeroPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.event_available_rounded, size: 16, color: HeroCard.onHero),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Estimasi sisa akhir $month',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: HeroCard.onHero,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              _Amount(
                ref.watch(budgetMonthEndEstimateProvider),
                size: 20,
                pending: failed ? 'Belum bisa dihitung' : 'Menghitung...',
              ),
              const SizedBox(height: 2),
              const Text('Perkiraan kalau sisa kuota bulan ini terpakai semua', style: soft),
            ],
          ),
        ),
      ],
    );
  }
}

/// Nominal, atau [pending] dengan ukuran huruf yang sama supaya kartu tidak melompat saat
/// angkanya selesai dimuat.
class _Amount extends StatelessWidget {
  final int? value;
  final double size;
  final String pending;

  const _Amount(this.value, {required this.size, required this.pending});

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value != null) return BigAmount(value, size: size, color: HeroCard.onHero);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        pending,
        style: AppTheme.amount(size, HeroCard.onHeroSoft, weight: FontWeight.w800),
      ),
    );
  }
}

class _Failed extends ConsumerWidget {
  const _Failed();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Total Saldo',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: HeroCard.onHero),
          ),
          const SizedBox(height: 8),
          const Text(
            'Saldo gagal dimuat',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: HeroCard.onHero),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => refreshHome(ref),
            style: FilledButton.styleFrom(
              backgroundColor: HeroCard.onHero,
              foregroundColor: AppSection.home.gradient.first,
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Coba lagi'),
          ),
        ],
      );
}
