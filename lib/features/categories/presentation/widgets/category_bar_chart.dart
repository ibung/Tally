import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/features/categories/presentation/widgets/category_breakdown_list.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Peringkat kategori dengan batang yang dibandingkan ke kategori terbesar.
class CategoryBarChart extends StatefulWidget {
  /// Terbesar lebih dulu.
  final List<CategoryChartItem> items;

  const CategoryBarChart({super.key, required this.items});

  @override
  State<CategoryBarChart> createState() => _CategoryBarChartState();
}

class _CategoryBarChartState extends State<CategoryBarChart> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TotalHero(items: widget.items),
          const SizedBox(height: 24),
          CategoryBreakdownList(
            title: 'Peringkat kategori',
            items: widget.items,
            selectedId: _selectedId,
            onTap: (id) => setState(() => _selectedId = id == _selectedId ? null : id),
            ranked: true,
          ),
        ],
      );
}

class _TotalHero extends StatelessWidget {
  final List<CategoryChartItem> items;

  const _TotalHero({required this.items});

  @override
  Widget build(BuildContext context) {
    final top = items.first;
    final topPercent = percentLabels([for (final item in items) item.totalAmount]).first;
    const soft = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: HeroCard.onHeroSoft);

    return HeroCard(
      section: AppSection.categories,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(categoryTotalLabel(top.type), style: soft),
          const SizedBox(height: 2),
          BigAmount(
            items.fold(0, (sum, item) => sum + item.totalAmount),
            color: HeroCard.onHero,
          ),
          Text('${items.length} kategori', style: soft),
          const SizedBox(height: 14),
          HeroPanel(
            child: Row(
              children: [
                const Icon(Icons.star_rounded, size: 18, color: HeroCard.onHero),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Terbesar: ${top.categoryName} ($topPercent)',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: soft.copyWith(color: HeroCard.onHero),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
