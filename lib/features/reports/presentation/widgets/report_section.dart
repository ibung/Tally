import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Judul dan kartu satu bagian laporan. Judulnya boleh dua baris, karena SectionHeader memotong
/// judul yang lebih panjang dari setengah layar.
class ReportSection extends StatelessWidget {
  final String title;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const ReportSection({
    super.key,
    required this.title,
    this.padding = const EdgeInsets.all(16),
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppTheme.textPrimary(context),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(padding: padding, child: child),
        ],
      );
}
