import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

String _typeLabel(CategoryType type) =>
    type == CategoryType.expense ? 'Pengeluaran' : 'Pemasukan';

/// Tab "Kelola Kategori": ringkasan, filter, lalu kategori per jenis.
class CategoryManageTab extends ConsumerWidget {
  /// Jenis yang ditampilkan. Null = semua.
  final CategoryType? type;
  final bool archived;
  final ValueChanged<CategoryType?> onTypeChanged;
  final ValueChanged<bool> onArchivedChanged;
  final ValueChanged<CategoryModel> onOpen;
  final VoidCallback onAdd;

  const CategoryManageTab({
    super.key,
    required this.type,
    required this.archived,
    required this.onTypeChanged,
    required this.onArchivedChanged,
    required this.onOpen,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: kScreenPadding,
        child: ref.watch(categoriesProvider).when(
              skipLoadingOnReload: true,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 80),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, __) => AppCard(
                padding: EdgeInsets.zero,
                child: EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: 'Kategori gagal dimuat',
                  message: 'Datamu masih tersimpan di HP ini. Coba muat ulang.',
                  actionLabel: 'Muat ulang',
                  onAction: () => ref.invalidate(categoriesProvider),
                ),
              ),
              data: (all) => _content(context, all),
            ),
      );

  Widget _content(BuildContext context, List<CategoryModel> all) {
    final shown = [
      for (final c in all)
        if (c.isArchived == archived && (type == null || c.type == type)) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CountHero(active: [for (final c in all) if (!c.isArchived) c]),
        const SizedBox(height: 24),
        SegmentedTabs<bool>(
          items: const [
            (value: false, label: 'Aktif', icon: null, color: null),
            (value: true, label: 'Diarsipkan', icon: null, color: null),
          ],
          value: archived,
          onChanged: onArchivedChanged,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in const [null, CategoryType.expense, CategoryType.income])
              PillChoice(
                label: t == null ? 'Semua' : _typeLabel(t),
                selected: t == type,
                onTap: () => onTypeChanged(t),
              ),
          ],
        ),
        if (shown.isEmpty) ...[
          const SizedBox(height: 16),
          AppCard(padding: EdgeInsets.zero, child: _empty()),
        ] else ...[
          if (archived) ...[
            const SizedBox(height: 16),
            Text(
              'Tidak muncul saat mencatat transaksi. Transaksi lamanya tetap dihitung di grafik.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textSecondary(context)),
            ),
          ],
          for (final t in const [CategoryType.expense, CategoryType.income])
            if (shown.where((c) => c.type == t).toList() case final group when group.isNotEmpty) ...[
              const SizedBox(height: 24),
              SectionHeader(_typeLabel(t), badge: TagChip('${group.length}')),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final (i, category) in group.indexed) ...[
                      if (i > 0) const Divider(indent: 70, endIndent: 14),
                      _CategoryRow(
                        key: ValueKey(category.id),
                        category: category,
                        onTap: () => onOpen(category),
                      ),
                    ],
                  ],
                ),
              ),
            ],
        ],
      ],
    );
  }

  Widget _empty() => archived
      ? const SizedBox(
          width: double.infinity,
          child: EmptyState(
            icon: Icons.archive_rounded,
            title: 'Tidak ada kategori di arsip',
            message: 'Kategori yang kamu arsipkan pindah ke sini.',
          ),
        )
      : SizedBox(
          width: double.infinity,
          child: EmptyState(
            icon: Icons.category_rounded,
            title: 'Belum ada kategori',
            message: 'Buat kategori supaya catatanmu mudah dikelompokkan.',
            actionLabel: 'Tambah Kategori',
            onAction: onAdd,
          ),
        );
}

class _CountHero extends StatelessWidget {
  final List<CategoryModel> active;

  const _CountHero({required this.active});

  @override
  Widget build(BuildContext context) => HeroCard(
        section: AppSection.categories,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Kategori Aktif',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: HeroCard.onHeroSoft),
            ),
            Text('${active.length}', style: AppTheme.amount(34, HeroCard.onHero, weight: FontWeight.w800)),
            const SizedBox(height: 14),
            Row(
              children: [
                for (final t in const [CategoryType.expense, CategoryType.income]) ...[
                  if (t == CategoryType.income) const SizedBox(width: 10),
                  Expanded(
                    child: _CountPanel(label: _typeLabel(t), count: active.where((c) => c.type == t).length),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
}

class _CountPanel extends StatelessWidget {
  final String label;
  final int count;

  const _CountPanel({required this.label, required this.count});

  @override
  Widget build(BuildContext context) => HeroPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: const TextStyle(fontSize: 12, color: HeroCard.onHeroSoft)),
            ),
            Text('$count', style: AppTheme.amount(18, HeroCard.onHero)),
          ],
        ),
      );
}

class _CategoryRow extends ConsumerWidget {
  final CategoryModel category;
  final VoidCallback onTap;

  const _CategoryRow({super.key, required this.category, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archived = category.isArchived;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Opacity(
              opacity: archived ? 0.55 : 1,
              child: IconTile(
                icon: CategoryIconHelper.getIcon(category.icon),
                color: ref.watch(categorySwatchesProvider).colorOf(context, category.id),
                size: 44,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: archived ? AppTheme.textSecondary(context) : AppTheme.textPrimary(context),
                    ),
                  ),
                  if (archived)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: TagChip('Diarsipkan', icon: Icons.archive_rounded),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.more_vert_rounded, size: 20, color: AppTheme.textSecondary(context)),
          ],
        ),
      ),
    );
  }
}
