import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

typedef HistoryTypeChoice = ({TransactionType? type, String label, IconData? icon, Color? color});

/// Pilihan jenis dengan warna maknanya. Jenis null = semua.
List<HistoryTypeChoice> historyTypeChoices(BuildContext context) => [
      (type: null, label: 'Semua', icon: null, color: null),
      (
        type: TransactionType.expense,
        label: TransactionType.expense.label,
        icon: Icons.arrow_upward_rounded,
        color: AppTheme.expense(context),
      ),
      (
        type: TransactionType.income,
        label: TransactionType.income.label,
        icon: Icons.arrow_downward_rounded,
        color: AppTheme.income(context),
      ),
      (
        type: TransactionType.transfer,
        label: TransactionType.transfer.label,
        icon: Icons.swap_horiz_rounded,
        color: AppTheme.transfer(context),
      ),
    ];

/// Dompet dan kategori di arsip tetap bisa disaring, karena transaksinya masih ada di Riwayat.
String withArchiveLabel(String name, {required bool isArchived}) =>
    isArchived ? '$name (arsip)' : name;

/// Pilihan jenis, lalu filter lain yang sedang aktif. Tiap filter dilepas dengan mengetuknya.
class HistoryFilterBar extends ConsumerWidget {
  const HistoryFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(historyFilterProvider.select((f) => f.type));

    void choose(TransactionType? type) {
      final next = type == selected ? null : type;
      ref.read(historyFilterProvider.notifier).update((f) => f
          .copyWith(type: next, clearType: next == null)
          .pruned(categories: ref.read(categoriesProvider).valueOrNull));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: kScreenPadding,
          child: Row(
            children: [
              for (final (i, choice) in historyTypeChoices(context).indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                PillChoice(
                  label: choice.label,
                  icon: choice.icon,
                  color: choice.color,
                  selected: choice.type == selected,
                  onTap: () => choose(choice.type),
                ),
              ],
            ],
          ),
        ),
        const _ActiveFilters(),
      ],
    );
  }
}

class _ActiveFilters extends ConsumerWidget {
  const _ActiveFilters();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(historyFilterProvider);
    final range = filter.rangeLabel;
    if (range == null && filter.walletId == null && filter.categoryId == null) {
      return const SizedBox.shrink();
    }

    final wallet = (ref.watch(walletsProvider).valueOrNull ?? const [])
        .where((w) => w.id == filter.walletId)
        .firstOrNull;
    final category = (ref.watch(categoriesProvider).valueOrNull ?? const [])
        .where((c) => c.id == filter.categoryId)
        .firstOrNull;

    void update(HistoryFilterState next) => ref.read(historyFilterProvider.notifier).state = next;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (range != null)
            _RemovableChip(
              icon: Icons.calendar_today_rounded,
              label: range,
              color: AppTheme.accent(context),
              onRemove: () => update(filter.copyWith(clearStartDate: true, clearEndDate: true)),
            ),
          if (filter.walletId != null)
            _RemovableChip(
              icon: Visuals.walletIcon(wallet?.type ?? 'other'),
              label: wallet == null
                  ? 'Dompet'
                  : withArchiveLabel(wallet.name, isArchived: wallet.isArchived),
              color: ref.watch(walletSwatchesProvider).colorOf(context, filter.walletId),
              onRemove: () => update(filter.copyWith(clearWallet: true)),
            ),
          if (filter.categoryId != null)
            _RemovableChip(
              icon: CategoryIconHelper.getIcon(category?.icon),
              // Nama dari daftar kategori, supaya ikut berubah saat kategorinya diganti nama.
              label: category == null
                  ? filter.categoryName ?? 'Kategori'
                  : withArchiveLabel(category.name, isArchived: category.isArchived),
              color: ref.watch(categorySwatchesProvider).colorOf(context, filter.categoryId),
              onRemove: () => update(filter.copyWith(clearCategory: true)),
            ),
          TextButton.icon(
            onPressed: () => update(const HistoryFilterState()),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text('Reset'),
          ),
        ],
      ),
    );
  }
}

class _RemovableChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onRemove;

  const _RemovableChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Lepas filter $label',
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          label: 'Lepas filter $label',
          excludeSemantics: true,
          onTap: onRemove,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRemove,
            // Bidang ketuk 48, lebih tinggi dari label yang terlihat.
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.tint(context, color),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.close_rounded, size: 16, color: AppTheme.textSecondary(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
