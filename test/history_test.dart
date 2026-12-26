import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/history/presentation/history_screen.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

// Fake Transaction Repository for History Tests
class FakeHistoryTransactionRepository implements TransactionRepository {
  final List<TransactionModel> _transactions = [];
  bool failDelete = false;

  void addTx(TransactionModel tx) => _transactions.add(tx);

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
    var result = List<TransactionModel>.from(_transactions);

    if (walletId != null) {
      result = result
          .where((t) =>
              t.walletId == walletId ||
              t.sourceWalletId == walletId ||
              t.destinationWalletId == walletId)
          .toList();
    }
    if (type != null) {
      result = result.where((t) => t.type.value == type && !t.isCorrection).toList();
    }
    if (localDate != null) {
      result = result.where((t) => t.localDate == localDate).toList();
    }
    if (startDate != null) {
      result = result.where((t) => t.localDate.compareTo(startDate) >= 0).toList();
    }
    if (endDate != null) {
      result = result.where((t) => t.localDate.compareTo(endDate) <= 0).toList();
    }
    if (categoryId == kUncategorizedCategoryId) {
      result = result.where((t) => t.categoryId == null).toList();
    } else if (categoryId != null) {
      result = result.where((t) => t.categoryId == categoryId).toList();
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.toLowerCase();
      result = result.where((t) {
        final noteMatch = t.note?.toLowerCase().contains(q) ?? false;
        final catMatch = t.categoryName?.toLowerCase().contains(q) ?? false;
        final walletMatch = t.walletName?.toLowerCase().contains(q) ?? false;
        return noteMatch || catMatch || walletMatch;
      }).toList();
    }

    result.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return result;
  }

  @override
  Future<TransactionModel?> getById(String id) async {
    try {
      return _transactions.firstWhere((t) => t.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int> insert(TransactionModel transaction) async {
    _transactions.add(transaction);
    return 1;
  }

  @override
  Future<int> update(TransactionModel transaction) async {
    final idx = _transactions.indexWhere((t) => t.id == transaction.id);
    if (idx != -1) {
      _transactions[idx] = transaction;
      return 1;
    }
    return 0;
  }

  @override
  Future<int> delete(String id) async {
    if (failDelete) throw StateError('database terkunci');
    _transactions.removeWhere((t) => t.id == id);
    return 1;
  }

  @override
  Future<({int income, int expense})> getDailySummary(String localDate) async =>
      (income: 0, expense: 0);
}

// Fake Wallet Repository
class FakeHistoryWalletRepository implements WalletRepository {
  @override
  Future<int> countOwnTransactions(String id) async => 0;

  final List<WalletModel> _wallets = [];

  void addWallet(WalletModel wallet) => _wallets.add(wallet);

  @override
  Future<List<WalletModel>> getAll({bool includeArchived = false}) async {
    if (includeArchived) return List.from(_wallets);
    return _wallets.where((w) => !w.isArchived).toList();
  }

  @override
  Future<WalletModel?> getById(String id) async {
    try {
      return _wallets.firstWhere((w) => w.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int> insert(WalletModel wallet) async {
    _wallets.add(wallet);
    return 1;
  }

  @override
  Future<int> update(WalletModel wallet) async {
    final idx = _wallets.indexWhere((w) => w.id == wallet.id);
    if (idx != -1) {
      _wallets[idx] = wallet;
      return 1;
    }
    return 0;
  }

  @override
  Future<int> archive(String id, {bool archived = true}) async => 1;

  @override
  Future<int> delete(String id) async => 1;

  @override
  Future<int> getWalletBalance(String walletId, {String? upToLocalDate}) async => 500000;
}

class FakeCategories extends CategoriesNotifier {
  FakeCategories(this.items);

  final List<CategoryModel> items;

  @override
  Future<List<CategoryModel>> build() async => items;
}

CategoryModel _category(String id, CategoryType type, {bool archived = false}) => CategoryModel(
      id: id,
      name: id,
      type: type,
      icon: 'food',
      isArchived: archived,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

WalletModel _wallet(String id, {bool archived = false}) => WalletModel(
      id: id,
      name: id,
      isArchived: archived,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

TransactionModel _tx(
  String id,
  TransactionType type,
  int amount,
  DateTime at, {
  String? category,
  String? note,
}) =>
    TransactionModel(
      id: id,
      type: type,
      amount: amount,
      categoryId: category,
      categoryName: category,
      note: note,
      occurredAt: at,
      localDate: DateFormatter.toLocalDate(at),
      createdAt: at,
      updatedAt: at,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  late FakeHistoryTransactionRepository fakeRepo;
  late FakeHistoryWalletRepository fakeWalletRepo;

  setUp(() {
    fakeRepo = FakeHistoryTransactionRepository();
    fakeWalletRepo = FakeHistoryWalletRepository();
  });

  group('HistoryFilterState Unit Tests', () {
    test('Default filter state has no active filters', () {
      const state = HistoryFilterState();
      expect(state.hasActiveFilter, false);
      expect(state.activeFilterCount, 0);
    });

    test('Adding filters updates hasActiveFilter and activeFilterCount', () {
      final state = const HistoryFilterState().copyWith(
        searchQuery: 'Makan',
        type: TransactionType.expense,
      );
      expect(state.hasActiveFilter, true);
      expect(state.activeFilterCount, 2);

      final resetState = state.reset();
      expect(resetState.hasActiveFilter, false);
    });
  });

  group('History Summary & Filtering Tests', () {
    test('Calculates totalIncome, totalExpense, and count correctly', () async {
      fakeRepo.addTx(TransactionModel(
        id: 'tx-1',
        type: TransactionType.income,
        amount: 500000,
        occurredAt: DateTime(2026, 10, 10, 10, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-2',
        type: TransactionType.expense,
        amount: 150000,
        occurredAt: DateTime(2026, 10, 10, 12, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-3',
        type: TransactionType.expense,
        amount: 50000,
        occurredAt: DateTime(2026, 10, 9, 8, 0),
        localDate: '2026-10-09',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      final container = ProviderContainer(
        overrides: [
          transactionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );

      final list = await container.read(historyTransactionsProvider.future);
      expect(list.length, 3);

      final summary = container.read(historySummaryProvider);
      expect(summary.count, 3);
      expect(summary.totalIncome, 500000);
      expect(summary.totalExpense, 200000);
    });

    test('Koreksi Saldo is included in history list and count but excluded from totalIncome and totalExpense', () async {
      fakeRepo.addTx(TransactionModel(
        id: 'tx-1',
        type: TransactionType.income,
        amount: 500000,
        categoryName: 'Gaji',
        occurredAt: DateTime(2026, 10, 10, 10, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-corr',
        type: TransactionType.income,
        amount: 200000,
        note: 'Koreksi Saldo',
        occurredAt: DateTime(2026, 10, 10, 11, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-2',
        type: TransactionType.expense,
        amount: 150000,
        occurredAt: DateTime(2026, 10, 10, 12, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      final container = ProviderContainer(
        overrides: [
          transactionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );

      final list = await container.read(historyTransactionsProvider.future);
      expect(list.length, 3);
      expect(list.any((t) => t.isCorrection), true);

      // Summary must count all 3 items, but totalIncome must only be 500000 (excluding 200000 correction)
      final summary = container.read(historySummaryProvider);
      expect(summary.count, 3);
      expect(summary.totalIncome, 500000);
      expect(summary.totalExpense, 150000);

      // When filtered by TransactionType.income, Koreksi Saldo should NOT appear
      container.read(historyFilterProvider.notifier).state =
          const HistoryFilterState(type: TransactionType.income);
      final incomeList = await container.read(historyTransactionsProvider.future);
      expect(incomeList.length, 1);
      expect(incomeList.first.id, 'tx-1');
    });

    test('Filtering by search query returns matching results', () async {
      fakeRepo.addTx(TransactionModel(
        id: 'tx-1',
        type: TransactionType.expense,
        amount: 25000,
        categoryName: 'Kopi Kenangan',
        note: 'Beli kopi americano',
        occurredAt: DateTime(2026, 10, 10),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-2',
        type: TransactionType.expense,
        amount: 50000,
        categoryName: 'Bensin',
        occurredAt: DateTime(2026, 10, 10),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      final container = ProviderContainer(
        overrides: [
          transactionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );

      container.read(historyFilterProvider.notifier).state =
          const HistoryFilterState(searchQuery: 'kopi');

      final results = await container.read(historyTransactionsProvider.future);
      expect(results.length, 1);
      expect(results.first.categoryName, 'Kopi Kenangan');
    });
  });

  group('HistoryScreen Widget Tests', () {
    testWidgets('Renders search bar, filter chips, summary strip, and grouped items',
        (tester) async {
      fakeRepo.addTx(TransactionModel(
        id: 'tx-1',
        type: TransactionType.expense,
        amount: 30000,
        categoryName: 'Makan Malam',
        walletName: 'Tunai',
        occurredAt: DateTime(2026, 10, 10, 19, 0),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeWalletRepo.addWallet(WalletModel(
        id: 'w-1',
        name: 'Tunai',
        openingBalance: 100000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      final container = ProviderContainer(
        overrides: [
          transactionRepositoryProvider.overrideWithValue(fakeRepo),
          walletRepositoryProvider.overrideWithValue(fakeWalletRepo),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: HistoryScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Check search input
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Cari catatan, kategori, dompet...'), findsOneWidget);

      // Check quick chips
      expect(find.text('Semua'), findsOneWidget);
      expect(find.text('Pengeluaran'), findsOneWidget);
      expect(find.text('Pemasukan'), findsOneWidget);
      expect(find.text('Transfer'), findsOneWidget);

      // Check summary strip
      expect(find.text('1 Transaksi'), findsOneWidget);

      // Check transaction item
      expect(find.text('Makan Malam'), findsOneWidget);
      expect(find.text('-Rp 30.000'), findsWidgets);
    });

    testWidgets('Tapping quick filter chip switches type filter', (tester) async {
      fakeRepo.addTx(TransactionModel(
        id: 'tx-1',
        type: TransactionType.income,
        amount: 100000,
        categoryName: 'Gaji',
        occurredAt: DateTime(2026, 10, 10),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      fakeRepo.addTx(TransactionModel(
        id: 'tx-2',
        type: TransactionType.expense,
        amount: 50000,
        categoryName: 'Belanja',
        occurredAt: DateTime(2026, 10, 10),
        localDate: '2026-10-10',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      final container = ProviderContainer(
        overrides: [
          transactionRepositoryProvider.overrideWithValue(fakeRepo),
          walletRepositoryProvider.overrideWithValue(fakeWalletRepo),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: HistoryScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Initially shows both
      expect(find.text('Gaji'), findsOneWidget);
      expect(find.text('Belanja'), findsOneWidget);

      // Tap 'Pengeluaran' chip
      await tester.tap(find.text('Pengeluaran'));
      await tester.pumpAndSettle();

      // Should only show Belanja
      expect(find.text('Belanja'), findsOneWidget);
      expect(find.text('Gaji'), findsNothing);
    });
  });

  group('Aturan filter', () {
    final categories = [
      _category('Makan', CategoryType.expense),
      _category('Gaji', CategoryType.income),
    ];

    test('kategori yang bukan milik jenis yang dipilih dilepas', () {
      const gaji = HistoryFilterState(categoryId: 'Gaji', categoryName: 'Gaji');
      String? after(TransactionType? type) =>
          gaji.copyWith(type: type).pruned(categories: categories).categoryId;
      expect(after(null), 'Gaji');
      expect(after(TransactionType.income), 'Gaji');
      expect(after(TransactionType.expense), isNull);
      expect(after(TransactionType.transfer), isNull);
    });

    test('dompet dan kategori yang sudah dihapus dilepas, yang belum dimuat dibiarkan', () {
      const filter = HistoryFilterState(walletId: 'lama', categoryId: 'lama', searchQuery: 'kopi');
      expect(identical(filter.pruned(), filter), isTrue);
      final pruned = filter.pruned(wallets: [_wallet('BCA')], categories: categories);
      expect((pruned.walletId, pruned.categoryId, pruned.searchQuery), (null, null, 'kopi'));
    });

    test('"Tanpa kategori" tidak memuat transfer dan koreksi saldo', () async {
      final at = DateTime(2026, 10, 10, 9);
      fakeRepo
        ..addTx(_tx('polos', TransactionType.expense, 1000, at))
        ..addTx(_tx('transfer', TransactionType.transfer, 1000, at))
        ..addTx(_tx('koreksi', TransactionType.expense, 1000, at, note: 'Koreksi Saldo'));
      final container = ProviderContainer(
        overrides: [transactionRepositoryProvider.overrideWithValue(fakeRepo)],
      );
      addTearDown(container.dispose);
      container.read(historyFilterProvider.notifier).state =
          const HistoryFilterState(categoryId: kUncategorizedCategoryId);
      final list = await container.read(historyTransactionsProvider.future);
      expect(list.map((t) => t.id), ['polos']);
    });

    test('daftar dikelompokkan per hari dengan selisih hari itu', () async {
      fakeRepo
        ..addTx(_tx('a', TransactionType.income, 50000, DateTime(2026, 10, 10, 12)))
        ..addTx(_tx('b', TransactionType.expense, 20000, DateTime(2026, 10, 10, 11)))
        ..addTx(_tx('c', TransactionType.transfer, 70000, DateTime(2026, 10, 10, 10)))
        ..addTx(_tx('d', TransactionType.expense, 5000, DateTime(2026, 10, 10, 9), note: 'Koreksi Saldo'))
        ..addTx(_tx('e', TransactionType.expense, 8000, DateTime(2026, 10, 9, 9)));
      final container = ProviderContainer(
        overrides: [transactionRepositoryProvider.overrideWithValue(fakeRepo)],
      );
      addTearDown(container.dispose);
      await container.read(historyTransactionsProvider.future);
      final rows = [
        for (final item in container.read(historyItemsProvider))
          switch (item) {
            HistoryDay(:final localDate, :final net) => '$localDate $net',
            HistoryEntry(:final tx, :final isFirst, :final isLast) =>
              '${tx.id}${isFirst ? ' awal' : ''}${isLast ? ' akhir' : ''}',
          },
      ];
      expect(rows, ['2026-10-10 30000', 'a awal', 'b', 'c', 'd akhir', '2026-10-09 -8000', 'e awal akhir']);
    });
  });

  group('Pencarian, lembar filter, dan geser hapus', () {
    Future<ProviderContainer> pumpHistory(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakeRepo
        ..addTx(_tx('makan', TransactionType.expense, 30000, DateTime(2026, 10, 10, 9), category: 'Makan'))
        ..addTx(_tx('gaji', TransactionType.income, 90000, DateTime(2026, 10, 9, 9), category: 'Gaji'));
      fakeWalletRepo
        ..addWallet(_wallet('BCA'))
        ..addWallet(_wallet('Dana', archived: true));
      final container = ProviderContainer(overrides: [
        transactionRepositoryProvider.overrideWithValue(fakeRepo),
        walletRepositoryProvider.overrideWithValue(fakeWalletRepo),
        categoriesProvider.overrideWith(() => FakeCategories([
              _category('Makan', CategoryType.expense),
              _category('Jajan', CategoryType.expense, archived: true),
              _category('Gaji', CategoryType.income),
            ])),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HistoryScreen()),
      ));
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('pencarian menunggu ketikan selesai, bisa dihapus, dan bisa direset', (tester) async {
      final container = await pumpHistory(tester);
      await tester.enterText(find.byType(TextField), 'mak');
      await tester.pump(const Duration(milliseconds: 100));
      expect(container.read(historyFilterProvider).searchQuery, isNull);
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(historyFilterProvider).searchQuery, 'mak');
      await tester.pumpAndSettle();
      expect(find.text('1 Transaksi'), findsOneWidget);

      await tester.tap(find.byTooltip('Hapus pencarian'));
      await tester.pumpAndSettle();
      expect(container.read(historyFilterProvider).searchQuery, isNull);
      expect(find.text('2 Transaksi'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada transaksi ditemukan'), findsOneWidget);
      await tester.tap(find.text('Reset filter'));
      await tester.pumpAndSettle();
      expect(find.text('2 Transaksi'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });

    testWidgets('mengganti jenis melepas kategori yang tidak cocok', (tester) async {
      final container = await pumpHistory(tester);
      container.read(historyFilterProvider.notifier).state =
          const HistoryFilterState(categoryId: 'Gaji', categoryName: 'Gaji');
      await tester.pumpAndSettle();
      expect(find.text('1 Transaksi'), findsOneWidget);
      await tester.tap(find.text('Pengeluaran'));
      await tester.pumpAndSettle();
      expect(container.read(historyFilterProvider).categoryId, isNull);
      expect(find.text('Makan'), findsOneWidget);
    });

    testWidgets('lembar filter memuat arsip dan kategori mengikuti jenis', (tester) async {
      final container = await pumpHistory(tester);
      await tester.tap(find.byTooltip('Filter'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      Finder choice(String label) => find.descendant(of: sheet, matching: find.text(label));

      Future<void> choose(String label) async {
        await tester.ensureVisible(choice(label));
        await tester.pumpAndSettle();
        await tester.tap(choice(label));
        await tester.pumpAndSettle();
      }

      await choose('Gaji');
      await choose('Pengeluaran');
      expect(choice('Gaji'), findsNothing);
      await choose('Dana (arsip)');
      await choose('Jajan (arsip)');
      expect(container.read(historyFilterProvider).hasActiveFilter, isFalse,
          reason: 'belum diterapkan');
      await tester.tap(find.text('Terapkan filter'));
      await tester.pumpAndSettle();
      final filter = container.read(historyFilterProvider);
      expect((filter.type, filter.walletId, filter.categoryId),
          (TransactionType.expense, 'Dana', 'Jajan'));

      // Tiap filter terlihat di layar dan dilepas dengan mengetuknya
      await tester.tap(find.text('Dana (arsip)'));
      await tester.pumpAndSettle();
      expect(container.read(historyFilterProvider).walletId, isNull);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(container.read(historyFilterProvider).hasActiveFilter, isFalse);
    });

    testWidgets('geser hapus yang gagal mengembalikan barisnya dan memberi tahu', (tester) async {
      await pumpHistory(tester);
      fakeRepo.failDelete = true;
      await tester.drag(find.byKey(const Key('tx_makan')), const Offset(-380, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Gagal menghapus. Coba lagi.'), findsOneWidget);
      expect(find.text('Makan').hitTestable(), findsOneWidget);
    });
  });
}
