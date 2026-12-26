import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/dashboard/presentation/widgets/load_error.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Ringkasan semua kuota aktif untuk bulan dari tanggal yang sedang dibuka.
class BudgetOverviewCard extends ConsumerWidget {
  const BudgetOverviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedDateForBudgetsProvider);
    return ref.watch(budgetsProvider).when(
          skipLoadingOnReload: true,
          loading: () => const AppCard(child: SizedBox(height: 180)),
          error: (_, __) => const LoadErrorCard('Kuota gagal dimuat'),
          data: (budgets) {
            final active = [
              for (final b in budgets)
                if (b.isActive) b,
            ];
            if (active.isEmpty) return const _NoBudgets();
            return _Overview(
              month: month,
              isCurrentMonth: DateUtils.isSameMonth(month, ref.watch(todayProvider)),
              budgets: active,
              summary: ref.watch(budgetMonthSummaryProvider),
            );
          },
        );
  }
}

class _NoBudgets extends StatelessWidget {
  const _NoBudgets();

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            IconTile(icon: Icons.pie_chart_rounded, color: AppTheme.accent(context), size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Belum ada kuota aktif',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context)),
              ),
            ),
            TextButton(onPressed: () => context.go('/budgets'), child: const Text('Atur kuota')),
          ],
        ),
      );
}

class _Overview extends StatelessWidget {
  final DateTime month;
  final bool isCurrentMonth;
  final List<DailyBudgetModel> budgets;
  final BudgetMonthSummary summary;

  const _Overview({
    required this.month,
    required this.isCurrentMonth,
    required this.budgets,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context));
    final isOver = summary.remaining < 0;
    final monthLabel = DateFormatter.formatMonthYear(month);

    return AppCard(
      onTap: () => context.go('/budgets'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        isCurrentMonth ? 'Kuota Bulan Ini' : 'Kuota $monthLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TagChip('${budgets.length}'),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 22, color: AppTheme.textSecondary(context)),
            ],
          ),
          const SizedBox(height: 12),
          // Semua kuota baru mulai setelah bulan ini
          if (summary.totalLimit == 0 && summary.totalSpent == 0)
            Text('Kuotamu belum berlaku di $monthLabel', style: soft)
          else ...[
            Text(isOver ? 'Defisit' : 'Tabungan/Sisa', style: soft),
            BigAmount(
              summary.remaining.abs(),
              size: 22,
              color: isOver ? AppTheme.expense(context) : AppTheme.textPrimary(context),
            ),
            const SizedBox(height: 10),
            ProgressBar(
              value: summary.totalLimit > 0 ? summary.totalSpent / summary.totalLimit : 1,
              color: isOver ? AppTheme.expense(context) : AppTheme.accent(context),
            ),
            const SizedBox(height: 8),
            Text(
              'Terpakai ${CurrencyFormatter.format(summary.totalSpent)} '
              'dari ${CurrencyFormatter.format(summary.totalLimit)}',
              style: soft,
            ),
            const SizedBox(height: 16),
            _BudgetStrip(budgets: budgets, month: month),
            if (isOver)
              _Notice(
                icon: Icons.error_outline_rounded,
                color: AppTheme.expense(context),
                text: 'Pengeluaran sudah melebihi total kuota dan Tabungan/Sisa',
              )
            else if (summary.hasDeficitCovered)
              _Notice(
                icon: Icons.savings_rounded,
                color: AppTheme.warning(context),
                text: 'Kelebihan kuota ${CurrencyFormatter.format(summary.deficitsCovered)} '
                    'ditutup dari Tabungan/Sisa',
              ),
          ],
        ],
      ),
    );
  }
}

/// Deretan kuota yang bisa digeser: ikon, warna, dan pemakaian masing-masing bulan ini.
class _BudgetStrip extends ConsumerWidget {
  final List<DailyBudgetModel> budgets;
  final DateTime month;

  const _BudgetStrip({required this.budgets, required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final swatches = ref.watch(budgetSwatchesProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final b in budgets)
            _BudgetItem(
              budget: b,
              plan: b.planForMonth(month),
              color: swatches.colorOf(context, b.id),
            ),
        ],
      ),
    );
  }
}

class _BudgetItem extends StatelessWidget {
  final DailyBudgetModel budget;
  final int plan;
  final Color color;

  const _BudgetItem({required this.budget, required this.plan, required this.color});

  @override
  Widget build(BuildContext context) {
    final spent = budget.monthSpent;
    final isOver = spent > plan;
    return Semantics(
      label: '${budget.name}, terpakai ${CurrencyFormatter.format(spent)} '
          'dari ${CurrencyFormatter.format(plan)}${isOver ? ', melebihi kuota' : ''}',
      excludeSemantics: true,
      child: Container(
        width: MediaQuery.textScalerOf(context).scale(66),
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconTile(icon: Visuals.budget(budget.name).icon, color: color, size: 44),
                if (isOver)
                  Positioned(
                    right: -5,
                    top: -5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: AppTheme.cardBg(context), shape: BoxShape.circle),
                      child: Icon(Icons.error_rounded, size: 18, color: AppTheme.expense(context)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            SizedBox(
              width: 44,
              child: ProgressBar(value: plan > 0 ? spent / plan : (isOver ? 1 : 0), color: color, height: 5),
            ),
            const SizedBox(height: 5),
            Text(
              budget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Notice({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 12.5, height: 1.35, color: AppTheme.textPrimary(context)),
              ),
            ),
          ],
        ),
      );
}
