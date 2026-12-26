import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_card.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_form_sheet.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_hero_card.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_options_sheet.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.budgets, child: _BudgetsView());
}

class _BudgetsView extends ConsumerStatefulWidget {
  const _BudgetsView();

  @override
  ConsumerState<_BudgetsView> createState() => _BudgetsViewState();
}

class _BudgetsViewState extends ConsumerState<_BudgetsView> {
  bool _showInactive = false;
  BudgetPeriod? _period; // null = Semua

  Future<void> _openOptions(DailyBudgetModel budget) async {
    final action = await BudgetOptionsSheet.show(
      context,
      budget: budget,
      color: ref.read(budgetSwatchesProvider).colorOf(context, budget.id),
    );
    if (!mounted) return;
    switch (action) {
      case null:
        break;
      case BudgetAction.edit:
        await BudgetFormSheet.show(context, budget: budget);
      case BudgetAction.toggle:
        await _toggle(budget);
      case BudgetAction.delete:
        await _delete(budget);
    }
  }

  Future<void> _toggle(DailyBudgetModel budget) async {
    if (budget.isActive) {
      final ok = await confirmDialog(
        context,
        title: 'Nonaktifkan "${budget.name}"?',
        message: 'Transaksi yang sudah dicatat tetap ada dan tetap memakai kuota ini. '
            'Kuotanya tidak lagi muncul saat mencatat transaksi dan tidak dihitung di rencana bulan ini. '
            'Kamu bisa mengaktifkannya lagi kapan saja.',
        confirmLabel: 'Nonaktifkan',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    await _apply(ref.read(budgetsProvider.notifier).toggleActive(budget.id, !budget.isActive));
  }

  Future<void> _delete(DailyBudgetModel budget) async {
    final ok = await confirmDialog(
      context,
      title: 'Hapus "${budget.name}"?',
      message: 'Transaksi yang sudah dicatat tetap ada dan saldo dompet tidak berubah, '
          'tetapi semuanya menjadi tanpa kuota. Kuota yang dihapus tidak bisa dikembalikan.',
      confirmLabel: 'Hapus',
    );
    if (!ok || !mounted) return;
    await _apply(ref.read(budgetsProvider.notifier).deleteBudget(budget.id));
  }

  Future<void> _apply(Future<void> change) async {
    try {
      await change;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is LedgerException ? e.message : 'Gagal menyimpan. Coba lagi.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      body: RefreshIndicator(
        color: AppTheme.accent(context),
        backgroundColor: AppTheme.cardBg(context),
        onRefresh: () => ref.read(budgetsProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: ref.watch(budgetsProvider).when(
                skipLoadingOnReload: true,
                loading: () => const [
                  SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
                ],
                error: (_, __) => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: EmptyState(
                        icon: Icons.error_outline_rounded,
                        title: 'Kuota gagal dimuat',
                        message: 'Datamu masih tersimpan di HP ini. Coba muat ulang.',
                        actionLabel: 'Muat ulang',
                        onAction: () => ref.invalidate(budgetsProvider),
                      ),
                    ),
                  ),
                ],
                data: _content,
              ),
        ),
      ),
    );
  }

  List<Widget> _content(List<DailyBudgetModel> all) {
    final date = ref.watch(selectedDateForBudgetsProvider);
    final swatches = ref.watch(budgetSwatchesProvider);
    final ofPeriod = [
      for (final b in all)
        if (_period == null || b.period == _period) b,
    ];
    final shown = [
      for (final b in ofPeriod)
        if (b.isActive != _showInactive) b,
    ];

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BudgetHeroCard(
                summary: BudgetMonthSummary.from(ofPeriod, date),
                period: _period,
                month: date,
              ),
              const SizedBox(height: 24),
              SegmentedTabs<BudgetPeriod?>(
                items: [
                  (value: null, label: 'Semua', icon: null, color: null),
                  for (final p in BudgetPeriod.values)
                    (value: p, label: p.label, icon: null, color: null),
                ],
                value: _period,
                onChanged: (p) => setState(() => _period = p),
              ),
              const SizedBox(height: 12),
              _listHeader(),
            ],
          ),
        ),
      ),
      if (shown.isEmpty)
        SliverFillRemaining(hasScrollBody: false, child: _empty())
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          sliver: SliverList.separated(
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) => BudgetCard(
              key: ValueKey(shown[i].id),
              budget: shown[i],
              date: date,
              color: swatches.colorOf(context, shown[i].id),
              onTap: () => _openOptions(shown[i]),
            ),
          ),
        ),
    ];
  }

  Widget _listHeader() => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final inactive in [false, true])
                _StatusTab(
                  label: inactive ? 'Nonaktif' : 'Aktif',
                  selected: _showInactive == inactive,
                  onTap: () => setState(() => _showInactive = inactive),
                ),
            ],
          ),
          ElevatedButton.icon(
            onPressed: () => BudgetFormSheet.show(context),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Tambah Kuota'),
          ),
        ],
      );

  Widget _empty() {
    if (_showInactive) {
      return const EmptyState(
        icon: Icons.pause_circle_outline_rounded,
        title: 'Tidak ada kuota nonaktif',
        message: 'Kuota yang kamu nonaktifkan pindah ke sini.',
      );
    }
    return switch (_period) {
      null => const EmptyState(
          icon: Icons.pie_chart_rounded,
          title: 'Belum ada kuota',
          message: 'Tambah kuota harian atau bulanan untuk membatasi pengeluaran.',
        ),
      BudgetPeriod.daily => const EmptyState(
          icon: Icons.today_rounded,
          title: 'Belum ada kuota harian',
          message: 'Cocok untuk pengeluaran tiap hari, misalnya makan.',
        ),
      BudgetPeriod.monthly => const EmptyState(
          icon: Icons.calendar_month_rounded,
          title: 'Belum ada kuota bulanan',
          message: 'Cocok untuk pengeluaran sekali sebulan, misalnya kos atau internet.',
        ),
    };
  }
}

/// Judul daftar yang sekaligus menjadi pilihan status kuota.
class _StatusTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _StatusTab({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 18, 10),
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: DefaultTextStyle.of(context).style.copyWith(
                    fontSize: 17,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.3,
                    color: selected ? AppTheme.textPrimary(context) : AppTheme.textSecondary(context),
                  ),
              child: Text(label),
            ),
          ),
        ),
      );
}
