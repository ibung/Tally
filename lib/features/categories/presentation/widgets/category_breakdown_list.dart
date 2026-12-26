import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/widgets/category_transactions_dropdown.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

const _expandDuration = Duration(milliseconds: 220);

String categoryTotalLabel(CategoryType type) =>
    type == CategoryType.expense ? 'Total Pengeluaran' : 'Total Pemasukan';

/// Daftar kategori di bawah grafik. Baris yang dipilih membuka transaksinya.
class CategoryBreakdownList extends ConsumerWidget {
  final String title;
  final List<CategoryChartItem> items;
  final String? selectedId;
  final ValueChanged<String> onTap;

  /// Menampilkan nomor peringkat, dengan batang dibandingkan ke kategori terbesar. Tanpa ini
  /// batangnya menunjukkan porsi dari total, sama dengan persentasenya.
  final bool ranked;

  const CategoryBreakdownList({
    super.key,
    required this.title,
    required this.items,
    required this.selectedId,
    required this.onTap,
    this.ranked = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final swatches = ref.watch(categorySwatchesProvider);
    final amounts = [for (final item in items) item.totalAmount];
    final percents = percentLabels(amounts);
    final whole = ranked ? amounts.reduce(math.max) : amounts.fold<int>(0, (a, b) => a + b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              for (final (i, item) in items.indexed)
                _BreakdownRow(
                  key: ValueKey(item.categoryId),
                  item: item,
                  percent: percents[i],
                  color: swatches.colorOf(context, item.categoryId),
                  bar: whole > 0 ? item.totalAmount / whole : 0,
                  rank: ranked ? i + 1 : null,
                  selected: item.categoryId == selectedId,
                  onTap: () => onTap(item.categoryId),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BreakdownRow extends StatefulWidget {
  final CategoryChartItem item;
  final String percent;
  final Color color;
  final double bar;
  final int? rank;
  final bool selected;
  final VoidCallback onTap;

  const _BreakdownRow({
    super.key,
    required this.item,
    required this.percent,
    required this.color,
    required this.bar,
    required this.rank,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_BreakdownRow> createState() => _BreakdownRowState();
}

class _BreakdownRowState extends State<_BreakdownRow> {
  bool _justOpened = false;

  @override
  void didUpdateWidget(_BreakdownRow old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _justOpened = widget.selected;
  }

  /// Baris lain di atasnya baru saja menutup, sehingga baris ini bisa terdorong ke luar layar.
  /// Hanya sekali setelah dibuka: muat ulang di latar belakang tidak boleh menggulir daftar.
  void _keepVisible() {
    if (!_justOpened) return;
    _justOpened = false;
    // Setelah frame ini, supaya tinggi akhir baris yang menutup sudah ikut dihitung.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: _expandDuration,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(18);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AnimatedContainer(
        duration: _expandDuration,
        decoration: BoxDecoration(
          color: widget.color.withValues(
            alpha: widget.selected ? (AppTheme.isDark(context) ? 0.10 : 0.07) : 0,
          ),
          borderRadius: shape,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: shape,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: widget.selected,
                child: InkWell(
                  onTap: widget.onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [_summary(context), const SizedBox(height: 10), _bar()]),
                  ),
                ),
              ),
              AnimatedSize(
                duration: _expandDuration,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: widget.selected
                    ? CategoryTransactionsDropdown(item: widget.item)
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar() {
    // Batang kategori yang sangat kecil tetap terlihat; angka pastinya ada di persentase.
    final value = math.max(widget.bar, 0.015);
    return widget.rank == null
        ? ProgressBar(value: value, color: widget.color, height: 6)
        : ProgressBar(value: value, color: widget.color, height: 14, track: Colors.transparent);
  }

  Widget _summary(BuildContext context) {
    final item = widget.item;
    final soft = TextStyle(fontSize: 12, color: AppTheme.textSecondary(context));
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          IconTile(icon: CategoryIconHelper.getIcon(item.categoryIcon), color: widget.color, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.categoryName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (widget.rank != null) ...[
                      Text('#${widget.rank}', style: soft.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        '${item.transactionCount} transaksi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: soft,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(item.totalAmount),
                    style: AppTheme.amount(14.5, AppTheme.textPrimary(context)),
                  ),
                ),
                const SizedBox(height: 2),
                Text(widget.percent, style: soft.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          AnimatedRotation(
            turns: widget.selected ? 0.5 : 0,
            duration: _expandDuration,
            // Bukan onEnd milik AnimatedSize: itu tidak terpanggil jika isinya berubah tinggi lagi
            // di tengah animasi, misalnya saat transaksinya selesai dimuat.
            onEnd: _keepVisible,
            child: Icon(Icons.expand_more_rounded, size: 20, color: AppTheme.textSecondary(context)),
          ),
        ],
      ),
    );
  }
}
