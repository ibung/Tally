import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Pemilih hari di Beranda. Panah dan pemilih tanggal berhenti di batas yang sama.
class DayNavigator extends ConsumerWidget {
  const DayNavigator({super.key});

  static final firstDay = DateTime(2020);
  static final lastDay = DateTime(2035, 12, 31);

  void _open(WidgetRef ref, DateTime date) {
    ref.read(selectedTransactionDateProvider.notifier).state = date;
    ref.read(selectedDateForBudgetsProvider.notifier).state = date;
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, DateTime date) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date.isBefore(firstDay)
          ? firstDay
          : date.isAfter(lastDay)
              ? lastDay
              : date,
      firstDate: firstDay,
      lastDate: lastDay,
    );
    if (picked != null && context.mounted) _open(ref, picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = DateUtils.dateOnly(ref.watch(selectedTransactionDateProvider));
    final today = ref.watch(todayProvider);

    final relative = DateFormatter.formatRelative(date);
    final [weekday, fullDate] = DateFormatter.formatFullDateWithDay(date).split(', ');
    final named = relative != DateFormatter.formatDate(date);

    return AppCard(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Hari Sebelumnya',
            onPressed: date.isAfter(firstDay) ? () => _open(ref, DateUtils.addDaysToDate(date, -1)) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _pick(context, ref, date),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      Icon(Icons.calendar_today_outlined, size: 18, color: AppTheme.accent(context)),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            named ? relative : weekday,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                          Text(
                            named ? DateFormatter.formatFullDay(date) : fullDate,
                            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Di dalam kedua panah, supaya panah tidak bergeser saat tombol ini muncul.
          if (date != today)
            TextButton(
              onPressed: () => _open(ref, today),
              style: TextButton.styleFrom(
                backgroundColor: AppTheme.tint(context, AppTheme.accent(context)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Hari ini', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          IconButton(
            tooltip: 'Hari Berikutnya',
            onPressed: date.isBefore(lastDay) ? () => _open(ref, DateUtils.addDaysToDate(date, 1)) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}
