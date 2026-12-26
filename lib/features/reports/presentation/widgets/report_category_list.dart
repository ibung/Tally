import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Daftar kategori laporan, terbesar lebih dulu. Batangnya menunjukkan porsi dari total.
class ReportCategoryList extends ConsumerWidget {
  final String title;
  final List<ReportLine> lines;

  const ReportCategoryList({super.key, required this.title, required this.lines});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final swatches = ref.watch(categorySwatchesProvider);
    final percents = percentLabels([for (final line in lines) line.total]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              for (final (i, line) in lines.indexed)
                _CategoryRow(
                  line: line,
                  percent: percents[i],
                  // Baris laporan tidak membawa id, tapi semua transaksi di dalamnya sekategori.
                  color: swatches.colorOf(context, line.transactions.first.categoryId),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final ReportLine line;
  final String percent;
  final Color color;

  const _CategoryRow({required this.line, required this.percent, required this.color});

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(fontSize: 12, color: AppTheme.textSecondary(context));
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                IconTile(
                  icon: CategoryIconHelper.getIcon(line.transactions.first.categoryIcon),
                  color: color,
                  size: 42,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text('${line.count} transaksi', style: soft),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          CurrencyFormatter.format(line.total),
                          style: AppTheme.amount(14.5, AppTheme.textPrimary(context)),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(percent, style: soft.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Kategori yang sangat kecil tetap terlihat; angka pastinya ada di persentase.
          ProgressBar(value: math.max(line.share, 0.015), color: color, height: 6),
        ],
      ),
    );
  }
}
