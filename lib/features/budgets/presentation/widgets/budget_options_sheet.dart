import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/widgets/ui.dart';

enum BudgetAction { edit, toggle, delete }

/// Menu satu kuota. Hanya mengembalikan pilihan; layar yang menjalankannya.
class BudgetOptionsSheet extends StatelessWidget {
  final DailyBudgetModel budget;
  final Color color;

  const BudgetOptionsSheet({super.key, required this.budget, required this.color});

  static Future<BudgetAction?> show(
    BuildContext context, {
    required DailyBudgetModel budget,
    required Color color,
  }) =>
      showAppSheet<BudgetAction>(
        context,
        builder: (_) => BudgetOptionsSheet(budget: budget, color: color),
      );

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: budget.name,
        subtitle: '${CurrencyFormatter.format(budget.limit)} ${budget.period.rateLabel}',
        icon: Visuals.budget(budget.name).icon,
        color: color,
        child: Column(
          children: [
            _Option(
              action: BudgetAction.edit,
              icon: Icons.edit_rounded,
              color: AppTheme.accent(context),
              title: 'Edit Kuota',
              subtitle: 'Ubah nama, batas, atau periodenya',
            ),
            if (budget.isActive)
              _Option(
                action: BudgetAction.toggle,
                icon: Icons.pause_rounded,
                color: AppTheme.warning(context),
                title: 'Nonaktifkan Kuota',
                subtitle: 'Sembunyikan saat mencatat transaksi',
              )
            else
              _Option(
                action: BudgetAction.toggle,
                icon: Icons.play_arrow_rounded,
                color: AppTheme.income(context),
                title: 'Aktifkan Kembali',
                subtitle: 'Pakai lagi saat mencatat transaksi',
              ),
            _Option(
              action: BudgetAction.delete,
              icon: Icons.delete_rounded,
              color: AppTheme.error(context),
              title: 'Hapus Kuota',
              subtitle: 'Transaksinya tetap ada, tanpa kuota',
            ),
          ],
        ),
      );
}

class _Option extends StatelessWidget {
  final BudgetAction action;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  const _Option({
    required this.action,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: IconTile(icon: icon, color: color, size: 42),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: action == BudgetAction.delete ? color : AppTheme.textPrimary(context),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
        ),
        onTap: () => Navigator.pop(context, action),
      );
}
