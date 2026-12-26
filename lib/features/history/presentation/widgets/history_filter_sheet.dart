import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/history/presentation/widgets/history_filter_bar.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

Future<void> showHistoryFilterSheet(BuildContext context) =>
    showAppSheet<void>(context, builder: (_) => const _HistoryFilterSheet());

/// Mengatur filter Riwayat. Pilihan baru berlaku setelah "Terapkan filter".
class _HistoryFilterSheet extends ConsumerStatefulWidget {
  const _HistoryFilterSheet();

  @override
  ConsumerState<_HistoryFilterSheet> createState() => _HistoryFilterSheetState();
}

class _HistoryFilterSheetState extends ConsumerState<_HistoryFilterSheet> {
  late HistoryFilterState _draft = ref.read(historyFilterProvider);

  void _change(HistoryFilterState next) => setState(
        () => _draft = next.pruned(categories: ref.read(categoriesProvider).valueOrNull),
      );

  void _setRange(DateTime? start, DateTime? end) => _change(_draft.copyWith(
        startDate: start,
        clearStartDate: start == null,
        endDate: end,
        clearEndDate: end == null,
      ));

  Future<void> _pickRange() async {
    final start = _draft.startDate, end = _draft.endDate;
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange:
          start != null && end != null ? DateTimeRange(start: start, end: end) : null,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) _setRange(picked.start, picked.end);
  }

  void _apply() {
    // Pencarian tidak diatur di sini. Dompet bisa saja terhapus oleh sinkron selama lembar terbuka.
    final query = ref.read(historyFilterProvider).searchQuery;
    ref.read(historyFilterProvider.notifier).state =
        _draft.copyWith(searchQuery: query, clearSearch: query == null).pruned(
              wallets: ref.read(walletsProvider).valueOrNull,
              categories: ref.read(categoriesProvider).valueOrNull,
            );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: 'Filter transaksi',
        icon: Icons.tune_rounded,
        footer: Row(
          children: [
            OutlinedButton(
              onPressed: _draft.sheetFilterCount == 0
                  ? null
                  : () => setState(() => _draft = const HistoryFilterState()),
              child: const Text('Reset'),
            ),
            const SizedBox(width: 10),
            Expanded(child: SubmitButton(label: 'Terapkan filter', onPressed: _apply)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Section('Rentang tanggal', children: _dates()),
            _Section('Jenis transaksi', children: _types()),
            _Section('Dompet', children: _wallets()),
            // Transfer tidak punya kategori.
            if (_draft.type != TransactionType.transfer) ..._categorySections(),
          ],
        ),
      );

  List<Widget> _dates() {
    final today = ref.watch(todayProvider);
    DateTime daysAgo(int days) => DateTime(today.year, today.month, today.day - days);
    final presets = <({String label, DateTime? start, DateTime? end})>[
      (label: 'Semua waktu', start: null, end: null),
      (label: 'Bulan ini', start: DateTime(today.year, today.month), end: today),
      (label: '7 hari terakhir', start: daysAgo(6), end: today),
      (label: '30 hari terakhir', start: daysAgo(29), end: today),
    ];
    final active =
        presets.indexWhere((p) => p.start == _draft.startDate && p.end == _draft.endDate);

    return [
      for (final (i, p) in presets.indexed)
        _FilterChoice(
          label: p.label,
          selected: i == active,
          onTap: () => _setRange(p.start, p.end),
        ),
      _FilterChoice(
        icon: Icons.calendar_today_rounded,
        label: active < 0 ? _draft.rangeLabel! : 'Pilih rentang...',
        selected: active < 0,
        onTap: _pickRange,
      ),
    ];
  }

  List<Widget> _types() => [
        for (final type in historyTypes)
          () {
            final visual = historyTypeVisual(context, type);
            return _FilterChoice(
              icon: visual.icon,
              label: visual.label,
              color: visual.color,
              selected: _draft.type == type,
              onTap: () => _change(_draft.copyWith(type: type, clearType: type == null)),
            );
          }(),
      ];

  List<Widget> _wallets() {
    final all = ref.watch(walletsProvider).valueOrNull ?? const [];
    final swatches = ref.watch(walletSwatchesProvider);
    return [
      _FilterChoice(
        label: 'Semua dompet',
        selected: _draft.walletId == null,
        onTap: () => _change(_draft.copyWith(clearWallet: true)),
      ),
      for (final w in [...all.where((w) => !w.isArchived), ...all.where((w) => w.isArchived)])
        _FilterChoice(
          icon: Visuals.walletIcon(w.type),
          label: withArchiveLabel(w.name, isArchived: w.isArchived),
          color: swatches.colorOf(context, w.id),
          selected: _draft.walletId == w.id,
          onTap: () => _change(_draft.copyWith(walletId: w.id)),
        ),
    ];
  }

  /// Hanya kategori milik jenis yang dipilih. Untuk semua jenis, pengeluaran dan pemasukan
  /// dipisah karena namanya boleh sama.
  List<Widget> _categorySections() {
    final all = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final type = _draft.type;
    List<Widget> of(CategoryType type) => [
          for (final archived in [false, true])
            for (final c in all.where((c) => c.type == type && c.isArchived == archived))
              _categoryChoice(c),
        ];

    return [
      _Section('Kategori', children: [
        _FilterChoice(
          label: 'Semua kategori',
          selected: _draft.categoryId == null,
          onTap: () => _change(_draft.copyWith(clearCategory: true)),
        ),
        _FilterChoice(
          label: 'Tanpa kategori',
          selected: _draft.categoryId == kUncategorizedCategoryId,
          onTap: () => _change(_draft.copyWith(
            categoryId: kUncategorizedCategoryId,
            categoryName: 'Tanpa Kategori',
          )),
        ),
        if (type == TransactionType.expense) ...of(CategoryType.expense),
        if (type == TransactionType.income) ...of(CategoryType.income),
      ]),
      if (type == null) ...[
        _Section('Kategori pengeluaran', children: of(CategoryType.expense)),
        _Section('Kategori pemasukan', children: of(CategoryType.income)),
      ],
    ];
  }

  Widget _categoryChoice(CategoryModel c) => _FilterChoice(
        icon: CategoryIconHelper.getIcon(c.icon),
        label: withArchiveLabel(c.name, isArchived: c.isArchived),
        color: ref.watch(categorySwatchesProvider).colorOf(context, c.id),
        selected: _draft.categoryId == c.id,
        onTap: () => _change(_draft.copyWith(categoryId: c.id, categoryName: c.name)),
      );
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section(this.title, {required this.children});

  @override
  Widget build(BuildContext context) => children.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FieldLabel(title),
              Wrap(spacing: 8, runSpacing: 8, children: children),
            ],
          ),
        );
}

/// Pilihan di dalam lembar. Mirip [PillChoice], tapi latarnya terlihat di atas warna lembar dan
/// nama yang panjang dipotong.
class _FilterChoice extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChoice({
    required this.label,
    this.icon,
    this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.accent(context);
    final fg = selected ? AppTheme.onAccent(context) : AppTheme.textPrimary(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c : AppTheme.subtleBg(context),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 17, color: selected ? fg : c),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
