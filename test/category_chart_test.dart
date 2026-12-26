import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/categories_screen.dart';
import 'package:tally/features/categories/presentation/helpers/donut_geometry.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_bar_chart.dart';
import 'package:tally/features/categories/presentation/widgets/category_pie_chart.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/repositories/category_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';

class FakeCategoryRepository implements CategoryRepository {
  final List<CategoryModel> _categories = [];
  final List<CategoryChartItem> _expenseChartItems = [];
  final List<CategoryChartItem> _incomeChartItems = [];

  void addCategory(CategoryModel c) => _categories.add(c);
  void setExpenseChartItems(List<CategoryChartItem> items) => _expenseChartItems
    ..clear()
    ..addAll(items);
  void setIncomeChartItems(List<CategoryChartItem> items) => _incomeChartItems
    ..clear()
    ..addAll(items);

  @override
  Future<List<CategoryModel>> getAll({
    CategoryType? type,
    bool includeArchived = false,
  }) async {
    return _categories.where((c) {
      if (!includeArchived && c.isArchived) return false;
      if (type != null && c.type != type) return false;
      return true;
    }).toList();
  }

  @override
  Future<CategoryModel?> getById(String id) async {
    return _categories.where((c) => c.id == id).firstOrNull;
  }

  @override
  Future<int> insert(CategoryModel category) async {
    _categories.add(category);
    return 1;
  }

  @override
  Future<int> update(CategoryModel category) async {
    final idx = _categories.indexWhere((c) => c.id == category.id);
    if (idx != -1) {
      _categories[idx] = category;
      return 1;
    }
    return 0;
  }

  @override
  Future<int> archive(String id, {bool archived = true}) async {
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx != -1) {
      _categories[idx] = _categories[idx].copyWith(isArchived: archived);
      return 1;
    }
    return 0;
  }

  @override
  Future<int> delete(String id) async {
    _categories.removeWhere((c) => c.id == id);
    return 1;
  }

  @override
  Future<List<CategoryChartItem>> getCategoryBreakdown({
    required CategoryType type,
    String? startDate,
    String? endDate,
  }) async {
    if (type == CategoryType.expense) {
      return _expenseChartItems;
    } else {
      return _incomeChartItems;
    }
  }
}

/// Sepuluh transaksi untuk kategori mana pun, dengan catatan yang menyebut kategorinya.
class FakeTransactionRepository extends TransactionRepository {
  @override
  Future<List<TransactionModel>> getAll({
    String? walletId,
    String? type,
    String? localDate,
    String? startDate,
    String? endDate,
    String? searchQuery,
    String? categoryId,
    int limit = -1,
    int offset = 0,
  }) async {
    final at = DateTime(2026, 1, 5, 12);
    return [
      for (var i = 0; i < 10; i++)
        TransactionModel(
          id: '$categoryId-$i',
          type: TransactionType.expense,
          amount: 1000,
          categoryId: categoryId,
          occurredAt: at,
          localDate: '2026-01-05',
          note: 'catatan $categoryId $i',
          createdAt: at,
          updatedAt: at,
        ),
    ];
  }
}

CategoryModel _category(String id, {required int day}) => CategoryModel(
      id: id,
      name: id,
      type: CategoryType.expense,
      icon: 'food',
      color: '#0A0A0A',
      createdAt: DateTime(2026, 1, day),
      updatedAt: DateTime(2026, 1, day),
    );

CategoryChartItem _item(String id, int amount) => CategoryChartItem(
      categoryId: id,
      categoryName: id,
      categoryIcon: 'food',
      categoryColor: '#0A0A0A',
      type: CategoryType.expense,
      totalAmount: amount,
      transactionCount: 10,
      percentage: 0,
    );

final _donut = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter != null && w.size == const Size(240, 240),
);

Future<void> _pump(WidgetTester tester, Widget home, {FakeCategoryRepository? repo}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      categoryRepositoryProvider.overrideWithValue(repo ?? FakeCategoryRepository()),
      transactionRepositoryProvider.overrideWithValue(FakeTransactionRepository()),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: home),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  group('CategoryChartItem, warna, dan bentuk donat', () {
    test('CategoryChartItem holds data correctly', () {
      const item = CategoryChartItem(
        categoryId: 'cat-1',
        categoryName: 'Makanan & Minuman',
        categoryIcon: 'food',
        categoryColor: '#0A0A0A',
        type: CategoryType.expense,
        totalAmount: 150000,
        transactionCount: 3,
        percentage: 0.6,
      );

      expect(item.categoryId, 'cat-1');
      expect(item.categoryName, 'Makanan & Minuman');
      expect(item.totalAmount, 150000);
      expect(item.percentage, 0.6);
      expect(item.transactionCount, 3);
      expect(item.type, CategoryType.expense);
    });

    test('17 kategori berikon sama mendapat warna berbeda di tema terang dan gelap', () async {
      final repo = FakeCategoryRepository();
      for (var i = 1; i <= 17; i++) {
        repo.addCategory(_category('k$i', day: i));
      }
      final container = ProviderContainer(
        overrides: [categoryRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await container.read(categoriesProvider.future);
      final swatches = container.read(categorySwatchesProvider);
      for (final brightness in Brightness.values) {
        expect({for (final s in swatches.values) s.of(brightness)}.length, 17);
      }
    });

    test('irisan donat memenuhi lingkaran dan yang kecil tetap punya lebar minimum', () {
      for (final amounts in [
        [100],
        [600, 400],
        [995, 5],
        [1000000000, 1, 1, 1],
        [500, 300, 45, 1, 1, 1, 1, 1],
        List.filled(100, 1),
      ]) {
        final slices = donutSlices(amounts);
        final least = math.min(minDonutSweep, math.pi / amounts.length);
        expect(slices.fold<double>(0, (sum, s) => sum + s.sweep), closeTo(2 * math.pi, 1e-6));
        for (final s in slices) {
          expect(s.sweep, greaterThanOrEqualTo(least - 1e-9), reason: '$amounts');
        }
      }
      expect(donutSlices([600, 400]).first.sweep, closeTo(2 * math.pi * 0.6, 1e-9));
    });

    test('irisan paling kecil punya bentuk yang bisa digambar', () {
      final path = donutSlicePath(
        donutSlices([1000000, 1]).last,
        center: Offset.zero,
        innerRadius: 82,
        outerRadius: 112,
        gap: 4,
        cornerRadius: 7,
      );
      expect(path, isNotNull);
      expect(path!.getBounds().height, greaterThan(20));
    });

    test('ketukan di donat mengenai irisan yang digambar di tempat itu', () {
      final slices = donutSlices([750, 250]);
      int? at(double x, double y) =>
          donutSliceAt(slices, Offset(x, y), innerRadius: 68, outerRadius: 128);
      expect(at(97, 0), 0);
      expect(at(0, 97), 0);
      expect(at(-60, -70), 1);
      expect(at(0, 0), isNull, reason: 'lubang tengah');
      expect(at(200, 0), isNull);
    });
  });

  group('Category Charts Widget Tests', () {
    final sampleExpenseItems = [
      const CategoryChartItem(
        categoryId: 'cat-1',
        categoryName: 'Makanan & Minuman',
        categoryIcon: 'food',
        categoryColor: '#0A0A0A',
        type: CategoryType.expense,
        totalAmount: 300000,
        transactionCount: 4,
        percentage: 0.6,
      ),
      const CategoryChartItem(
        categoryId: 'cat-2',
        categoryName: 'Transportasi',
        categoryIcon: 'transport',
        categoryColor: '#0A0A0A',
        type: CategoryType.expense,
        totalAmount: 200000,
        transactionCount: 2,
        percentage: 0.4,
      ),
    ];

    testWidgets('CategoryPieChart renders donut breakdown and percentages', (tester) async {
      await _pump(
        tester,
        Scaffold(body: SingleChildScrollView(child: CategoryPieChart(items: sampleExpenseItems))),
      );

      expect(find.text('Total Pengeluaran'), findsOneWidget);
      expect(find.text('Rp 500.000'), findsOneWidget);
      expect(find.text('Makanan & Minuman'), findsOneWidget);
      expect(find.text('Transportasi'), findsOneWidget);
      expect(find.text('60,0%'), findsOneWidget);
      expect(find.text('40,0%'), findsOneWidget);
    });

    testWidgets('CategoryBarChart renders ranking and bar labels', (tester) async {
      await _pump(
        tester,
        Scaffold(body: SingleChildScrollView(child: CategoryBarChart(items: sampleExpenseItems))),
      );

      expect(find.text('Total Pengeluaran'), findsOneWidget);
      expect(find.text('Rp 500.000'), findsOneWidget);
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('Makanan & Minuman'), findsWidgets);
      expect(find.text('Transportasi'), findsOneWidget);
      expect(find.text('Rp 300.000'), findsOneWidget);
      expect(find.text('Rp 200.000'), findsOneWidget);
    });

    testWidgets('CategoriesScreen switches between Grafik and Kelola Kategori tabs', (tester) async {
      final fakeRepo = FakeCategoryRepository();
      fakeRepo.setExpenseChartItems(sampleExpenseItems);
      fakeRepo.addCategory(
        CategoryModel(
          id: 'cat-1',
          name: 'Makanan & Minuman',
          type: CategoryType.expense,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            categoryRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const MaterialApp(
            home: CategoriesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts in Grafik Analisis tab by default
      expect(find.text('Grafik Analisis'), findsOneWidget);
      expect(find.text('Kelola Kategori'), findsWidgets);
      expect(find.text('Pengeluaran'), findsWidgets);
      expect(find.text('Pemasukan'), findsOneWidget);

      // Tap 'Kelola Kategori' tab
      await tester.tap(find.text('Kelola Kategori').first);
      await tester.pumpAndSettle();

      // Now shows list management items
      expect(find.text('Kategori Aktif'), findsOneWidget);
      expect(find.text('Tambah'), findsOneWidget);

      // Tap back to 'Grafik Analisis' tab
      await tester.tap(find.text('Grafik Analisis'));
      await tester.pumpAndSettle();

      // Ganti ke grafik batang
      await tester.tap(find.byTooltip('Lihat grafik batang'));
      await tester.pumpAndSettle();
      expect(find.text('#1'), findsOneWidget);
      expect(find.byTooltip('Lihat grafik donat'), findsOneWidget);
    });

    testWidgets('mengetuk irisan sama dengan mengetuk baris kategorinya', (tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        Scaffold(body: SingleChildScrollView(child: CategoryPieChart(items: sampleExpenseItems))),
      );
      final center = tester.getCenter(_donut);

      await tester.tapAt(center + const Offset(-97, 0));
      await tester.pumpAndSettle();
      expect(find.text('40,0%'), findsNWidgets(2), reason: 'tengah donat dan baris');
      expect(find.text('Total Pengeluaran'), findsNothing);
      expect(find.text('catatan cat-2 0'), findsOneWidget);

      await tester.tapAt(center + const Offset(97, 0));
      await tester.pumpAndSettle();
      expect(find.text('60,0%'), findsNWidgets(2));
      expect(find.text('catatan cat-1 0'), findsOneWidget);
      expect(find.text('catatan cat-2 0'), findsNothing);

      // Baris yang sama menutup pilihan dari donat.
      await tester.tap(find.text('60,0%').last);
      await tester.pumpAndSettle();
      expect(find.text('Total Pengeluaran'), findsOneWidget);
      expect(find.text('catatan cat-1 0'), findsNothing);
    });

    testWidgets('baris yang dibuka tetap di layar saat baris di atasnya menutup', (tester) async {
      tester.view.physicalSize = const Size(392, 873);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = FakeCategoryRepository()
        ..setExpenseChartItems([for (var i = 0; i < 12; i++) _item('k$i', 1000 - i)]);
      await _pump(tester, const CategoriesScreen(), repo: repo);
      Finder row(int i) => find.byKey(ValueKey('k$i'));
      Future<void> open(int i) async {
        await Scrollable.ensureVisible(tester.element(row(i)));
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getTopLeft(row(i)) + const Offset(120, 30));
        await tester.pumpAndSettle();
        expect(find.text('catatan k$i 0'), findsOneWidget);
      }

      await open(2);
      await open(4);
      expect(find.text('catatan k2 0'), findsNothing);
      expect(tester.getTopLeft(row(4)).dy, inInclusiveRange(-1, 700));
    });

    testWidgets('muat ulang di latar belakang tidak menggeser atau menutup daftar', (tester) async {
      tester.view.physicalSize = const Size(392, 873);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = FakeCategoryRepository()
        ..setExpenseChartItems([for (var i = 0; i < 6; i++) _item('k$i', 1000 - i)]);
      await _pump(tester, const CategoriesScreen(), repo: repo);
      final row = find.byKey(const ValueKey('k1'));
      await Scrollable.ensureVisible(tester.element(row));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(row) + const Offset(120, 30));
      await tester.pumpAndSettle();
      // Setelah terbuka, daftar cukup panjang untuk menaruh baris ini di tepi atas.
      await Scrollable.ensureVisible(tester.element(row));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(200, 600), const Offset(0, -300));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(row).dy;
      expect(before, lessThan(0));

      final container = ProviderScope.containerOf(tester.element(find.byType(CategoriesScreen)));
      container.read(transactionsVersionProvider.notifier).state++;
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row).dy, before);
      expect(find.text('catatan k1 9'), findsOneWidget);
    });
  });
}
