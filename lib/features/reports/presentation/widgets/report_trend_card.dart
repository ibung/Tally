import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Pengeluaran per hari atau per bulan, dengan yang tertinggi ditonjolkan.
class ReportTrendCard extends StatelessWidget {
  final ReportData data;

  const ReportTrendCard({super.key, required this.data});

  static final _day = DateFormat('d/M', 'id_ID');
  static final _month = DateFormat('MMM', 'id_ID');
  static final _monthYear = DateFormat('MMM yy', 'id_ID');

  String _label(DateTime date) {
    if (!data.trendIsMonthly) return _day.format(date);
    final oneYear = data.period.start.year == data.period.end.year;
    return (oneYear ? _month : _monthYear).format(date);
  }

  @override
  Widget build(BuildContext context) {
    final points = data.trend;
    final peak = points.reduce((a, b) => b.total > a.total ? b : a);
    final peakDate = data.trendIsMonthly
        ? DateFormatter.formatMonthYear(peak.date)
        : DateFormatter.formatFullDay(peak.date);
    final summary = 'Tertinggi: $peakDate · ${CurrencyFormatter.format(peak.total)}';
    final accent = AppTheme.accent(context);
    // Paling banyak lima label di bawah batang, supaya tetap terbaca di teks besar.
    final labelEvery = (points.length / 5).ceil();
    final rest = points.length % labelEvery;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(data.trendIsMonthly ? 'Pengeluaran per bulan' : 'Pengeluaran per hari'),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                summary,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary(context),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final point in points)
                      Expanded(
                        child: _Bar(
                          fraction: point.total / peak.total,
                          color: identical(point, peak) ? accent : accent.withValues(alpha: 0.35),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: Row(
                  children: [
                    // Total flex sama dengan jumlah batang, jadi label tepat di bawah batangnya.
                    for (var i = 0; i + labelEvery <= points.length; i += labelEvery)
                      Expanded(
                        flex: labelEvery,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _label(points[i].date),
                            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context)),
                          ),
                        ),
                      ),
                    if (rest > 0) Spacer(flex: rest),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  final double fraction;
  final Color color;

  const _Bar({required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        alignment: Alignment.bottomCenter,
        widthFactor: 0.74,
        // Pengeluaran yang sangat kecil tetap terlihat, hari tanpa pengeluaran tetap kosong.
        heightFactor: fraction == 0 ? 0 : math.max(fraction, 0.015),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ),
      );
}
