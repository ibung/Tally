import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/helpers/donut_geometry.dart';
import 'package:tally/features/categories/presentation/widgets/category_breakdown_list.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

const _donutSize = 240.0;
const _outerRadius = 112.0;
const _innerRadius = 82.0;

/// Donat dengan total di tengahnya, lalu rincian tiap kategori. Mengetuk irisan sama dengan
/// mengetuk baris kategorinya.
class CategoryPieChart extends ConsumerStatefulWidget {
  final List<CategoryChartItem> items;

  const CategoryPieChart({super.key, required this.items});

  @override
  ConsumerState<CategoryPieChart> createState() => _CategoryPieChartState();
}

class _CategoryPieChartState extends ConsumerState<CategoryPieChart> {
  // Id, bukan nomor urut: urutan berubah saat data dimuat ulang.
  String? _selectedId;

  void _toggle(String? id) => setState(() => _selectedId = id == _selectedId ? null : id);

  void _onDonutTap(Offset position, List<DonutSlice> slices) {
    final index = donutSliceAt(
      slices,
      position - const Offset(_donutSize / 2, _donutSize / 2),
      // Area sentuh lebih lebar dari cincinnya.
      innerRadius: _innerRadius - 14,
      outerRadius: _donutSize / 2 + 8,
    );
    _toggle(index == null ? null : widget.items[index].categoryId);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final swatches = ref.watch(categorySwatchesProvider);
    final amounts = [for (final item in items) item.totalAmount];
    final percents = percentLabels(amounts);
    final slices = donutSlices(amounts);
    final selected = items.indexWhere((item) => item.categoryId == _selectedId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          child: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _onDonutTap(details.localPosition, slices),
              child: SizedBox.square(
                dimension: _donutSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Semantics(
                      image: true,
                      label: 'Grafik donat: ${[
                        for (final (i, item) in items.indexed) '${item.categoryName} ${percents[i]}',
                      ].join(', ')}',
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, _) => TweenAnimationBuilder<double>(
                          tween: Tween(end: selected < 0 ? 0 : 1),
                          duration: const Duration(milliseconds: 220),
                          builder: (context, focus, _) => CustomPaint(
                            size: const Size.square(_donutSize),
                            painter: _DonutPainter(
                              slices: slices,
                              colors: [
                                for (final item in items) swatches.colorOf(context, item.categoryId),
                              ],
                              selected: selected,
                              focus: focus,
                              progress: progress,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 136,
                      // Ruang di dalam cincin tetap, jadi teksnya hanya boleh membesar sedikit.
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.15,
                        child: selected < 0
                            ? _DonutTotal(items: items)
                            : _DonutSelection(
                                item: items[selected],
                                percent: percents[selected],
                                color: swatches.colorOf(context, items[selected].categoryId),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        CategoryBreakdownList(
          title: 'Rincian kategori',
          items: items,
          selectedId: _selectedId,
          onTap: _toggle,
        ),
      ],
    );
  }
}

class _DonutTotal extends StatelessWidget {
  final List<CategoryChartItem> items;

  const _DonutTotal({required this.items});

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: AppTheme.textSecondary(context),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(categoryTotalLabel(items.first.type), textAlign: TextAlign.center, style: soft),
        const SizedBox(height: 2),
        BigAmount(
          items.fold(0, (sum, item) => sum + item.totalAmount),
          size: 22,
          color: AppTheme.textPrimary(context),
        ),
        const SizedBox(height: 2),
        Text('${items.length} kategori', style: soft.copyWith(fontSize: 12)),
      ],
    );
  }
}

class _DonutSelection extends StatelessWidget {
  final CategoryChartItem item;
  final String percent;
  final Color color;

  const _DonutSelection({required this.item, required this.percent, required this.color});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon: CategoryIconHelper.getIcon(item.categoryIcon), color: color, size: 36),
          const SizedBox(height: 6),
          Text(
            item.categoryName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary(context),
            ),
          ),
          BigAmount(item.totalAmount, size: 19, color: AppTheme.textPrimary(context)),
          Text(
            percent,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary(context),
            ),
          ),
        ],
      );
}

class _DonutPainter extends CustomPainter {
  final List<DonutSlice> slices;
  final List<Color> colors;

  /// Irisan terpilih, atau -1. [focus] 0 sampai 1 meredupkan irisan lainnya.
  final int selected;
  final double focus;

  /// Bagian lingkaran yang sudah terbuka saat grafik pertama kali muncul.
  final double progress;

  const _DonutPainter({
    required this.slices,
    required this.colors,
    required this.selected,
    required this.focus,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, slice) in slices.indexed) {
      final path = donutSlicePath(
        (start: slice.start * progress, sweep: slice.sweep * progress),
        center: size.center(Offset.zero),
        innerRadius: _innerRadius,
        outerRadius: _outerRadius + (i == selected ? 6 * focus : 0),
        gap: slices.length > 1 ? 4 : 0,
        cornerRadius: 7,
      );
      if (path == null) continue;
      final dimmed = selected >= 0 && i != selected;
      canvas.drawPath(
        path,
        Paint()..color = dimmed ? colors[i].withValues(alpha: 1 - 0.7 * focus) : colors[i],
      );
    }
  }

  // Dibuat ulang hanya saat data, pilihan, atau animasinya berubah.
  @override
  bool shouldRepaint(_DonutPainter old) => true;
}
