import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/repositories/category_repository.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  return CategoryRepository();
});

class CategoriesNotifier extends AsyncNotifier<List<CategoryModel>>
    with LedgerNotifier<List<CategoryModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<CategoryModel>> build() =>
      ref.read(categoryRepositoryProvider).getAll(includeArchived: true);

  /// Nama kembar membuat dua baris yang sama di grafik dan daftar pilihan.
  Future<void> _checkName(String name, CategoryType type, {String? exceptId}) async {
    final key = name.trim().toLowerCase();
    final all = await ref.read(categoryRepositoryProvider).getAll(type: type, includeArchived: true);
    for (final c in all) {
      if (c.id == exceptId || c.name.trim().toLowerCase() != key) continue;
      throw LedgerException(c.isArchived
          ? 'Kategori "${c.name}" sudah ada di arsip. Aktifkan lagi dari tab Kategori.'
          : 'Kategori "${c.name}" sudah ada.');
    }
  }

  Future<void> createCategory({
    required String name,
    required CategoryType type,
    String? icon,
    String? color,
  }) async {
    await _checkName(name, type);
    final now = DateTime.now();
    final category = CategoryModel(
      id: _uuid.v4(),
      name: name.trim(),
      type: type,
      icon: icon ?? 'other',
      color: color ?? '#0A0A0A',
      isArchived: false,
      createdAt: now,
      updatedAt: now,
    );

    await ref.read(categoryRepositoryProvider).insert(category);
    await commitChange();
  }

  Future<void> updateCategory({
    required String id,
    required String name,
    required CategoryType type,
    String? icon,
    String? color,
  }) async {
    final repo = ref.read(categoryRepositoryProvider);
    final current = await repo.getById(id);
    if (current == null) throw const LedgerException('Kategori ini sudah dihapus di HP lain.');
    if (name.trim().toLowerCase() != current.name.trim().toLowerCase() || type != current.type) {
      await _checkName(name, type, exceptId: id);
    }
    if (type != current.type) {
      final used = await ref.read(transactionRepositoryProvider).getAll(categoryId: id, limit: 1);
      if (used.isNotEmpty) {
        throw const LedgerException('Jenis kategori yang sudah dipakai transaksi tidak bisa diubah.');
      }
    }

    final updated = current.copyWith(
      name: name.trim(),
      type: type,
      icon: icon ?? current.icon,
      color: color ?? current.color,
      updatedAt: DateTime.now(),
    );

    await repo.update(updated);
    await commitChange();
  }

  Future<void> toggleArchive(String id, bool archived) async {
    await ref.read(categoryRepositoryProvider).archive(id, archived: archived);
    await commitChange();
  }

  Future<void> deleteCategory(String id) async {
    await ref.read(categoryRepositoryProvider).delete(id);
    await commitChange();
  }
}

final categoriesProvider =
    AsyncNotifierProvider<CategoriesNotifier, List<CategoryModel>>(
  CategoriesNotifier.new,
);

final activeCategoriesProvider = Provider<List<CategoryModel>>((ref) {
  final all = ref.watch(categoriesProvider).valueOrNull ?? [];
  return all.where((c) => !c.isArchived).toList();
});

final expenseCategoriesProvider = Provider<List<CategoryModel>>((ref) {
  final active = ref.watch(activeCategoriesProvider);
  return active.where((c) => c.type == CategoryType.expense).toList();
});

final incomeCategoriesProvider = Provider<List<CategoryModel>>((ref) {
  final active = ref.watch(activeCategoriesProvider);
  return active.where((c) => c.type == CategoryType.income).toList();
});

enum CategoryChartPeriod {
  thisMonth('Bulan Ini'),
  lastMonth('Bulan Lalu'),
  last30Days('30 Hari'),
  allTime('Semua');

  final String label;
  const CategoryChartPeriod(this.label);

  /// Rentang tanggal lokal (inklusif) relatif terhadap [now]. Null = tanpa batas.
  /// "Bulan Ini" berhenti di hari ini, sama dengan di Laporan.
  ({DateTime? start, DateTime? end}) range(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    switch (this) {
      case CategoryChartPeriod.thisMonth:
        return (start: DateTime(now.year, now.month, 1), end: today);
      case CategoryChartPeriod.lastMonth:
        return (
          start: DateTime(now.year, now.month - 1, 1),
          end: DateTime(now.year, now.month, 0),
        );
      case CategoryChartPeriod.last30Days:
        // 30 hari termasuk hari ini
        return (start: DateTime(now.year, now.month, now.day - 29), end: today);
      case CategoryChartPeriod.allTime:
        return (start: null, end: null);
    }
  }
}

final categoryChartPeriodProvider = StateProvider<CategoryChartPeriod>((ref) {
  return CategoryChartPeriod.thisMonth;
});

final categoryChartTypeProvider = StateProvider<CategoryType>((ref) {
  return CategoryType.expense;
});

final categoryChartDataProvider =
    FutureProvider.autoDispose<List<CategoryChartItem>>((ref) async {
  // Otomatis refresh saat transaksi atau kategori berubah
  ref.watch(transactionsVersionProvider);
  ref.watch(categoriesProvider);

  final repo = ref.watch(categoryRepositoryProvider);
  final type = ref.watch(categoryChartTypeProvider);
  final period = ref.watch(categoryChartPeriodProvider);

  final range = period.range(ref.watch(todayProvider));

  return repo.getCategoryBreakdown(
    type: type,
    startDate: range.start != null ? DateFormatter.toLocalDate(range.start!) : null,
    endDate: range.end != null ? DateFormatter.toLocalDate(range.end!) : null,
  );
});

/// Jumlah transaksi yang ditampilkan pada dropdown rincian kategori.
const categoryDetailPreviewLimit = 10;

/// Transaksi terbaru suatu kategori pada periode & tipe grafik yang aktif.
/// Dimuat saat dropdown kategori dibuka saja (autoDispose).
final categoryTransactionsProvider = FutureProvider.autoDispose
    .family<List<TransactionModel>, String>((ref, categoryId) async {
  ref.watch(transactionsVersionProvider);
  final type = ref.watch(categoryChartTypeProvider);
  final range = ref.watch(categoryChartPeriodProvider).range(ref.watch(todayProvider));

  return ref.read(transactionRepositoryProvider).getAll(
        categoryId: categoryId,
        type: type.value,
        startDate: range.start != null ? DateFormatter.toLocalDate(range.start!) : null,
        endDate: range.end != null ? DateFormatter.toLocalDate(range.end!) : null,
        limit: categoryDetailPreviewLimit,
      );
});
