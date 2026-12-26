import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_bar_chart.dart';
import 'package:tally/features/categories/presentation/widgets/category_pie_chart.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/widgets/ui.dart';

enum CategoryChartStyle { pie, bar }

/// Tab "Grafik Analisis": pilihan jenis, bentuk grafik, dan periode, lalu grafiknya.
class CategoryChartTab extends ConsumerWidget {
  final CategoryChartStyle style;
  final ValueChanged<CategoryChartStyle> onStyleChanged;

  const CategoryChartTab({super.key, required this.style, required this.onStyleChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = ref.watch(categoryChartTypeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: kScreenPadding,
          child: Row(
            children: [
              Expanded(
                child: SegmentedTabs<CategoryType>(
                  items: [
                    (
                      value: CategoryType.expense,
                      label: 'Pengeluaran',
                      icon: null,
                      color: AppTheme.expense(context),
                    ),
                    (
                      value: CategoryType.income,
                      label: 'Pemasukan',
                      icon: null,
                      color: AppTheme.income(context),
                    ),
                  ],
                  value: type,
                  onChanged: (t) => ref.read(categoryChartTypeProvider.notifier).state = t,
                ),
              ),
              const SizedBox(width: 10),
              _StyleButton(style: style, onChanged: onStyleChanged),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _PeriodPills(),
        const SizedBox(height: 16),
        Padding(
          padding: kScreenPadding,
          child: ref.watch(categoryChartDataProvider).when(
                skipLoadingOnReload: true,
                loading: () => const AppCard(
                  child: SizedBox(height: 260, child: Center(child: CircularProgressIndicator())),
                ),
                error: (_, __) => _Message(
                  child: EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Grafik gagal dimuat',
                    message: 'Datamu masih tersimpan di HP ini. Coba muat ulang.',
                    actionLabel: 'Muat ulang',
                    onAction: () => ref.invalidate(categoryChartDataProvider),
                  ),
                ),
                data: (items) => items.isEmpty
                    ? const _Message(child: _EmptyChart())
                    : switch (style) {
                        CategoryChartStyle.pie => CategoryPieChart(items: items),
                        CategoryChartStyle.bar => CategoryBarChart(items: items),
                      },
              ),
        ),
      ],
    );
  }
}

/// Mengganti ke bentuk grafik yang satunya. Satu tombol, supaya jenis tetap terbaca di HP kecil.
class _StyleButton extends StatelessWidget {
  final CategoryChartStyle style;
  final ValueChanged<CategoryChartStyle> onChanged;

  const _StyleButton({required this.style, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final isPie = style == CategoryChartStyle.pie;
    return IconButton(
      tooltip: isPie ? 'Lihat grafik batang' : 'Lihat grafik donat',
      onPressed: () => onChanged(isPie ? CategoryChartStyle.bar : CategoryChartStyle.pie),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(48),
        backgroundColor: AppTheme.tint(context, AppTheme.accent(context)),
        foregroundColor: AppTheme.accent(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      icon: Icon(isPie ? Icons.bar_chart_rounded : Icons.donut_large_rounded, size: 22),
    );
  }
}

class _PeriodPills extends ConsumerWidget {
  const _PeriodPills();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(categoryChartPeriodProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: kScreenPadding,
      child: Row(
        children: [
          for (final (i, period) in CategoryChartPeriod.values.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            PillChoice(
              label: period.label,
              selected: period == selected,
              onTap: () => ref.read(categoryChartPeriodProvider.notifier).state = period,
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyChart extends ConsumerWidget {
  const _EmptyChart();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expense = ref.watch(categoryChartTypeProvider) == CategoryType.expense;
    final all = ref.watch(categoryChartPeriodProvider) == CategoryChartPeriod.allTime;
    return EmptyState(
      icon: Icons.donut_large_rounded,
      title: expense ? 'Belum ada pengeluaran' : 'Belum ada pemasukan',
      message: all
          ? 'Catat transaksi dulu, nanti grafiknya muncul di sini.'
          : 'Tidak ada catatan di periode ini. Coba pilih periode lain di atas.',
    );
  }
}

/// Kartu pesan pengganti grafik.
class _Message extends StatelessWidget {
  final Widget child;

  const _Message({required this.child});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: EdgeInsets.zero,
        child: SizedBox(width: double.infinity, child: child),
      );
}
