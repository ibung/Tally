import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_chart_tab.dart';
import 'package:tally/features/categories/presentation/widgets/category_form_sheet.dart';
import 'package:tally/features/categories/presentation/widgets/category_manage_tab.dart';
import 'package:tally/features/categories/presentation/widgets/category_options_sheet.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.categories, child: _CategoriesBody());
}

enum _Tab { chart, manage }

class _CategoriesBody extends ConsumerStatefulWidget {
  const _CategoriesBody();

  @override
  ConsumerState<_CategoriesBody> createState() => _CategoriesBodyState();
}

class _CategoriesBodyState extends ConsumerState<_CategoriesBody> {
  _Tab _tab = _Tab.chart;
  CategoryChartStyle _chartStyle = CategoryChartStyle.pie;
  CategoryType? _type; // null = Semua
  bool _archived = false;

  Future<void> _refresh() async {
    if (_tab == _Tab.manage) return ref.read(categoriesProvider.notifier).refresh();
    ref.invalidate(categoryChartDataProvider);
    try {
      await ref.read(categoryChartDataProvider.future);
    } catch (_) {
      // Kegagalannya sudah tampil di tempat grafik.
    }
  }

  void _add() => CategoryFormSheet.show(context, defaultType: _type);

  Future<void> _openOptions(CategoryModel category) async {
    final action = await CategoryOptionsSheet.show(
      context,
      category: category,
      color: ref.read(categorySwatchesProvider).colorOf(context, category.id),
    );
    if (!mounted) return;
    switch (action) {
      case null:
        break;
      case CategoryAction.edit:
        await CategoryFormSheet.show(context, category: category);
      case CategoryAction.toggleArchive:
        await _toggleArchive(category);
      case CategoryAction.delete:
        await _delete(category);
    }
  }

  Future<void> _toggleArchive(CategoryModel category) async {
    final archive = !category.isArchived;
    if (archive) {
      final ok = await confirmDialog(
        context,
        title: 'Arsipkan "${category.name}"?',
        message: 'Kategori ini tidak muncul lagi saat mencatat transaksi. Transaksi yang sudah '
            'dicatat tetap memakai kategori ini dan tetap dihitung di grafik. '
            'Kamu bisa memulihkannya kapan saja.',
        confirmLabel: 'Arsipkan',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    await _apply(
      () => ref.read(categoriesProvider.notifier).toggleArchive(category.id, archive),
      done: 'Kategori "${category.name}" ${archive ? 'diarsipkan' : 'dipulihkan'}',
    );
  }

  Future<void> _delete(CategoryModel category) async {
    final ok = await confirmDialog(
      context,
      title: 'Hapus "${category.name}"?',
      message: 'Transaksi yang sudah dicatat tetap ada dan saldo dompet tidak berubah, tetapi '
          'di grafik semuanya masuk ke "Tanpa Kategori". '
          'Kategori yang dihapus tidak bisa dikembalikan.',
      confirmLabel: 'Hapus',
    );
    if (!ok || !mounted) return;
    await _apply(
      () => ref.read(categoriesProvider.notifier).deleteCategory(category.id),
      done: 'Kategori "${category.name}" dihapus',
    );
  }

  Future<void> _apply(Future<void> Function() change, {required String done}) async {
    var message = done;
    try {
      await change();
    } catch (e) {
      message = e is LedgerException ? e.message : 'Gagal menyimpan. Coba lagi.';
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: _tab == _Tab.manage
            ? FloatingActionButton.extended(
                // Beranda punya tombol sejenis; tag bawaan yang sama akan bentrok saat pindah halaman.
                heroTag: null,
                onPressed: _add,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Tambah'),
              )
            : null,
        body: RefreshIndicator(
          backgroundColor: AppTheme.cardBg(context),
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                sliver: SliverToBoxAdapter(
                  child: SegmentedTabs<_Tab>(
                    items: const [
                      (value: _Tab.chart, label: 'Grafik Analisis', icon: null, color: null),
                      (value: _Tab.manage, label: 'Kelola Kategori', icon: null, color: null),
                    ],
                    value: _tab,
                    onChanged: (tab) => setState(() => _tab = tab),
                  ),
                ),
              ),
              SliverPadding(
                // Ruang bawah supaya baris terakhir tidak tertutup tombol Tambah
                padding: EdgeInsets.only(bottom: _tab == _Tab.manage ? 96 : 24),
                sliver: SliverToBoxAdapter(
                  child: switch (_tab) {
                    _Tab.chart => CategoryChartTab(
                        style: _chartStyle,
                        onStyleChanged: (style) => setState(() => _chartStyle = style),
                      ),
                    _Tab.manage => CategoryManageTab(
                        type: _type,
                        archived: _archived,
                        onTypeChanged: (type) => setState(() => _type = type),
                        onArchivedChanged: (archived) => setState(() => _archived = archived),
                        onOpen: _openOptions,
                        onAdd: _add,
                      ),
                  },
                ),
              ),
            ],
          ),
        ),
      );
}
