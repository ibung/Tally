import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/dashboard/presentation/widgets/load_error.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Uang masuk dan keluar pada hari yang sedang dibuka.
class DailyCashFlowCard extends ConsumerWidget {
  const DailyCashFlowCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(dailySummaryProvider).when(
        skipLoadingOnReload: true,
        loading: () => const AppCard(child: SizedBox(height: 66)),
        error: (_, __) => const LoadErrorCard('Pemasukan dan pengeluaran gagal dimuat'),
        data: (day) {
          final net = day.income - day.expense;
          return AppCard(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Flow(
                        label: 'Pemasukan',
                        icon: Icons.arrow_downward_rounded,
                        color: AppTheme.income(context),
                        amount: day.income,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _Flow(
                        label: 'Pengeluaran',
                        icon: Icons.arrow_upward_rounded,
                        color: AppTheme.expense(context),
                        amount: -day.expense,
                      ),
                    ),
                  ],
                ),
                if (day.income > 0 && day.expense > 0) ...[
                  const Divider(height: 25),
                  Row(
                    children: [
                      Text(
                        'Arus kas bersih',
                        style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(_signed(net), style: AppTheme.amount(14, AppTheme.textPrimary(context))),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
}

String _signed(int amount) => '${amount > 0 ? '+' : ''}${CurrencyFormatter.format(amount)}';

class _Flow extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  /// Negatif untuk uang keluar.
  final int amount;

  const _Flow({required this.label, required this.icon, required this.color, required this.amount});

  @override
  Widget build(BuildContext context) => Column(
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
              _signed(amount),
              style: AppTheme.amount(
                18,
                amount == 0 ? AppTheme.textSecondary(context) : color,
                weight: FontWeight.w800,
              ),
            ),
          ),
        ],
      );
}
