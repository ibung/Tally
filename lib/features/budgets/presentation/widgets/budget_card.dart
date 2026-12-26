import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Pemakaian mulai diperingatkan dari 80% batas.
const _nearLimit = 0.8;

/// Satu kuota: batas, pemakaian, dan sisanya pada [date].
class BudgetCard extends ConsumerWidget {
  final DailyBudgetModel budget;
  final DateTime date;
  final Color color;
  final VoidCallback onTap;

  const BudgetCard({
    super.key,
    required this.budget,
    required this.date,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final over = budget.isOverBudget;
    final alert = over
        ? AppTheme.expense(context)
        : budget.spent >= budget.limit * _nearLimit
            ? AppTheme.warning(context)
            : null;
    final soft = TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.textSecondary(context));

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                IconTile(icon: Visuals.budget(budget.name).icon, color: color, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        budget.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                      Text(
                        '${CurrencyFormatter.format(budget.limit)} ${budget.period.rateLabel}',
                        style: soft,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.38),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (over) ...[
                              Icon(Icons.warning_rounded, size: 14, color: alert),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              over ? 'Lebih' : 'Sisa',
                              style: over
                                  ? soft.copyWith(color: alert, fontWeight: FontWeight.w700)
                                  : soft,
                            ),
                          ],
                        ),
                        Text(
                          CurrencyFormatter.format(budget.remaining.abs()),
                          style: AppTheme.amount(
                            16,
                            alert ?? AppTheme.textPrimary(context),
                            weight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.more_vert_rounded, size: 18, color: AppTheme.textMuted(context)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ProgressBar(
            value: budget.limit > 0 ? budget.spent / budget.limit : (over ? 1 : 0),
            color: alert ?? color,
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text('Terpakai ${CurrencyFormatter.format(budget.spent)}', style: soft),
              Text(_timeLabel(ref.watch(todayProvider)), style: soft),
            ],
          ),
        ],
      ),
    );
  }

  /// Harian: hari yang ditampilkan. Bulanan: sisa hari sampai akhir bulan.
  String _timeLabel(DateTime today) {
    if (budget.isDaily) {
      final start = DateTime.tryParse(budget.baseStartDate ?? budget.startDate);
      if (start != null && start.isAfter(date)) return 'Mulai ${DateFormatter.formatDate(start)}';
      return DateFormatter.formatRelative(date);
    }
    if (date.year != today.year || date.month != today.month) {
      return DateFormatter.formatMonthYear(date);
    }
    final daysLeft = DateTime(today.year, today.month + 1, 0).day - today.day;
    return daysLeft == 0 ? 'Hari terakhir' : '$daysLeft hari lagi';
  }
}
