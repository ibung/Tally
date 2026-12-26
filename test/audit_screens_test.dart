// Audit layar (Beranda, Riwayat, Kategori, Laporan). Tiap tes menyatakan
// perilaku yang BENAR, jadi tes yang gagal = cacat yang masih ada.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/app.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/theme_provider.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_pie_chart.dart';
import 'package:tally/features/history/presentation/history_screen.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/reports/presentation/providers/report_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';

late Directory _tmp;
int _seq = 0;

final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);
String _key(DateTime d) => DateFormatter.toLocalDate(d);

Future<void> _wallet(String id, {String? name, int opening = 0, bool archived = false}) async {
  final db = await DatabaseHelper.instance.database;
  await db.insert('wallets', {
    'id': id,
    'name': name ?? id,
    'type': 'cash',
    'opening_balance': opening,
    'is_archived': archived ? 1 : 0,
    'created_at': '2026-01-01T00:00:00.000',
    'updated_at': '2026-01-01T00:00:00.000',
  });
}

Future<void> _category(String id, {String? name, String type = 'expense', String icon = 'food'}) async {
  final db = await DatabaseHelper.instance.database;
  await db.insert('categories', {
    'id': id,
    'name': name ?? id,
    'type': type,
    'icon': icon,
    'color': '#0A0A0A',
    'is_archived': 0,
    'created_at': '2026-01-01T00:00:00.000',
    'updated_at': '2026-01-01T00:00:00.000',
  });
}

Future<void> _budget(String id, {String? name, int limit = 25000, String period = 'daily', String start = '2026-01-01'}) async {
  final db = await DatabaseHelper.instance.database;
  await db.insert('daily_budgets', {
    'id': id,
    'name': name ?? id,
    'daily_limit': limit,
    'start_date': start,
    'end_date': null,
    'period': period,
    'is_active': 1,
    'created_at': '2026-01-01T00:00:00.000',
    'updated_at': '2026-01-01T00:00:00.000',
  });
}

Map<String, Object?> _txRow(
  String type,
  int amount,
  DateTime at, {
  String? id,
  String? wallet = 'w1',
  String? src,
  String? dst,
  String? category,
  String? budget,
  String? note,
}) =>
    {
      'id': id ?? 'tx${_seq++}',
      'type': type,
      'amount': amount,
      'category_id': category,
      'wallet_id': type == 'transfer' ? null : wallet,
      'source_wallet_id': src,
      'destination_wallet_id': dst,
      'budget_id': budget,
      'occurred_at': at.toIso8601String(),
      'local_date': _key(at),
      'note': note,
      'created_at': at.toIso8601String(),
      'updated_at': at.toIso8601String(),
    };

Future<void> _insert(Iterable<Map<String, Object?>> rows) async {
  final db = await DatabaseHelper.instance.database;
  final batch = db.batch();
  for (final r in rows) {
    batch.insert('transactions', r);
  }
  await batch.commit(noResult: true);
}

ProviderContainer _container() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

/// Menunggu provider async yang dimuat ulang karena dependensinya berubah.
Future<void> _idle() => Future<void>.delayed(const Duration(milliseconds: 250));

/// Nilai akhir provider, dengan pendengar aktif seperti saat layarnya terbuka.
Future<T> _value<T>(ProviderContainer c, ProviderListenable<AsyncValue<T>> p) async {
  c.listen(p, (_, __) {});
  for (var i = 0; i < 200; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    final v = c.read(p);
    if (!v.isLoading && v.hasValue) return v.requireValue;
  }
  throw StateError('provider tidak selesai dimuat');
}

ByteData _font(String name) =>
    ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

/// Daftar kategori tetap tanpa database, semuanya berikon sama supaya berebut warna yang sama.
class _FixedCategories extends CategoriesNotifier {
  _FixedCategories(this.ids);

  final List<String> ids;

  @override
  Future<List<CategoryModel>> build() async => [
        for (final (i, id) in ids.indexed)
          CategoryModel(
            id: id,
            name: id,
            type: CategoryType.expense,
            icon: 'food',
            color: '#0A0A0A',
            createdAt: DateTime(2026, 1, i + 1),
            updatedAt: DateTime(2026, 1, i + 1),
          ),
      ];
}

// ---------------------------------------------------------------- widget app

Future<void> _settle(WidgetTester t, [int ms = 300]) async {
  // Layar memanggil database beberapa kali berantai; tiap panggilan butuh satu
  // giliran async sungguhan, jadi ulangi sampai tidak ada yang masih memuat.
  final loops = (ms / 40).ceil();
  for (var i = 0; i < 60; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 25));
    if (i >= loops && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

void _appTest(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    try {
      await body(t);
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.runAsync(() => DatabaseHelper.instance.closeDatabase());
      await t.pump(const Duration(seconds: 11));
    }
  });
}

Future<ProviderContainer> _launch(
  WidgetTester t, {
  Size size = const Size(400, 800),
  double textScale = 1.0,
  bool dark = false,
  List<Override> overrides = const [],
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(ProviderScope(
    overrides: [
      initialThemeModeProvider.overrideWithValue(dark ? ThemeMode.dark : ThemeMode.light),
      ...overrides,
    ],
    child: const TallyApp(),
  ));
  await t.pump(const Duration(milliseconds: 1100)); // splash
  await _settle(t, 500);
  return ProviderScope.containerOf(t.element(find.byType(TallyApp)));
}

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(find.text(label).hitTestable().last);
  await _settle(t, 500);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('id_ID', null);
    // Font asli supaya ukuran teks sama dengan di HP (font uji Ahem 2x lebih lebar).
    await (FontLoader('Roboto')
          ..addFont(Future.value(_font('Roboto-Regular.ttf')))
          ..addFont(Future.value(_font('Roboto-Bold.ttf'))))
        .load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_audit_screens_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() async {
    await DatabaseHelper.instance.closeDatabase();
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Riwayat', () {
    test('H1 total & jumlah riwayat benar untuk lebih dari 300 transaksi', () async {
      await _wallet('w1');
      await _insert([
        for (var i = 0; i < 350; i++)
          _txRow('expense', 1000, _today.subtract(Duration(days: i % 50)).add(Duration(minutes: i))),
      ]);
      final c = _container();
      await _value(c, historyTransactionsProvider);
      final s = c.read(historySummaryProvider);
      expect((s.count, s.totalExpense), (350, 350000));
    });

    test('H2 cari nama dompet menemukan transfer dari/ke dompet itu', () async {
      await _wallet('w1', name: 'Tunai Utama');
      await _wallet('w2', name: 'GoPay');
      await _insert([_txRow('transfer', 50000, _now, id: 'tf', src: 'w1', dst: 'w2')]);
      final r = await TransactionRepository().getAll(searchQuery: 'gopay');
      expect(r.map((t) => t.id), ['tf']);
    });

    test('H3 karakter % dan _ pada pencarian dibaca apa adanya', () async {
      await _wallet('w1');
      await _insert([
        _txRow('expense', 1000, _now, id: 'diskon', note: 'diskon 50%'),
        _txRow('expense', 1000, _now, id: 'biasa', note: 'bakso 5000'),
      ]);
      final repo = TransactionRepository();
      expect((await repo.getAll(searchQuery: '50%')).map((t) => t.id), ['diskon']);
      expect((await repo.getAll(searchQuery: '_')).map((t) => t.id), isEmpty);
    });

    test('H4 filter Transfer tidak menyembunyikan transfer bercatatan "koreksi saldo"', () async {
      await _wallet('w1');
      await _wallet('w2');
      await _insert([
        _txRow('transfer', 50000, _now, id: 'tf', src: 'w1', dst: 'w2', note: 'koreksi saldo gopay'),
      ]);
      expect((await TransactionRepository().getAll(type: 'transfer')).map((t) => t.id), ['tf']);
    });

    test('H5 pengeluaran asli yang catatannya memuat "koreksi saldo" tetap dihitung', () async {
      await _wallet('w1');
      await _category('makan');
      await _budget('b1');
      await _insert([
        _txRow('expense', 75000, _now,
            category: 'makan', budget: 'b1', note: 'Makan bareng, sekalian koreksi saldo kemarin'),
      ]);
      final c = _container();
      final chart = await _value(c, categoryChartDataProvider);
      final report = await _value(c, reportDataProvider);
      final home = await _value(c, dailySummaryProvider);
      expect((home.expense, chart.fold<int>(0, (s, i) => s + i.totalAmount), report.totalExpense),
          (75000, 75000, 75000));
    });

    test('H6 urutan transaksi berjam sama konsisten antara Beranda dan Riwayat', () async {
      await _wallet('w1');
      await _insert([
        for (final id in ['pertama', 'kedua', 'ketiga']) _txRow('expense', 1000, _now, id: id),
      ]);
      final repo = TransactionRepository();
      final history = (await repo.getAll()).map((t) => t.id).toList();
      final home = (await repo.getAll(localDate: _key(_now))).map((t) => t.id).toList();
      expect(home, history);
      expect(history.first, 'ketiga', reason: 'yang terakhir dicatat harus paling atas');
    });

    test('H7a ganti nama kategori langsung terlihat di Riwayat', () async {
      await _wallet('w1');
      await _category('k1', name: 'Lama');
      await _insert([_txRow('expense', 1000, _now, category: 'k1')]);
      final c = _container();
      await _value(c, categoriesProvider);
      expect((await _value(c, historyTransactionsProvider)).single.categoryName, 'Lama');
      await c.read(categoriesProvider.notifier).updateCategory(
          id: 'k1', name: 'Baru', type: CategoryType.expense);
      await _idle();
      expect((await _value(c, historyTransactionsProvider)).single.categoryName, 'Baru');
    });

    test('H7b hapus dompet langsung menghapus transaksinya dari Beranda & Riwayat', () async {
      await _wallet('w1');
      await _insert([_txRow('expense', 70000, _now)]);
      final c = _container();
      await _value(c, historyTransactionsProvider);
      await _value(c, transactionsProvider);
      await _value(c, dailySummaryProvider);
      await _value(c, walletsProvider);
      await c.read(walletsProvider.notifier).deleteWallet('w1');
      await _idle();
      expect((
        c.read(historyTransactionsProvider).valueOrNull?.length,
        c.read(transactionsProvider).valueOrNull?.length,
        c.read(dailySummaryProvider).valueOrNull?.expense,
      ), (0, 0, 0));
    });

    test('H7c ganti nama dompet langsung terlihat di Riwayat', () async {
      await _wallet('w1', name: 'Lama');
      await _insert([_txRow('income', 1000, _now)]);
      final c = _container();
      await _value(c, walletsProvider);
      expect((await _value(c, historyTransactionsProvider)).single.walletName, 'Lama');
      await c.read(walletsProvider.notifier).updateWallet(id: 'w1', name: 'Baru', type: 'cash');
      await _idle();
      expect((await _value(c, historyTransactionsProvider)).single.walletName, 'Baru');
    });

    test('H8 filter dompet dilepas setelah dompet itu dihapus', () async {
      await _wallet('w1');
      await _wallet('w2');
      final c = _container();
      await _value(c, walletsProvider);
      c.read(historyFilterProvider.notifier).state = const HistoryFilterState(walletId: 'w2');
      await c.read(walletsProvider.notifier).deleteWallet('w2');
      await _idle();
      expect(c.read(historyFilterProvider).walletId, isNull);
    });
  });

  group('Konsistensi angka antar layar', () {
    test('K1 satu hari campuran: Beranda = Riwayat = Kategori = Laporan', () async {
      await _wallet('aktif', opening: 1000000);
      await _wallet('arsip', opening: 1000000, archived: true);
      await _category('makan');
      await _insert([
        _txRow('expense', 50000, _now, wallet: 'aktif', category: 'makan'),
        _txRow('expense', 100000, _now, wallet: 'arsip', category: 'makan'),
        _txRow('expense', 20000, _now, wallet: 'aktif'), // tanpa kategori
        _txRow('expense', 7000, _now, wallet: 'aktif', note: 'Koreksi Saldo'),
        _txRow('transfer', 30000, _now, src: 'arsip', dst: 'aktif'),
      ]);
      final c = _container();
      final home = await _value(c, dailySummaryProvider);
      c.read(historyFilterProvider.notifier).state =
          HistoryFilterState(startDate: _today, endDate: _today);
      await _value(c, historyTransactionsProvider);
      final history = c.read(historySummaryProvider);
      final chart = await _value(c, categoryChartDataProvider);
      c.listen(reportPeriodProvider, (_, __) {});
      c.read(reportPeriodProvider.notifier).state = ReportPeriod(start: _today, end: _today);
      final report = await _value(c, reportDataProvider);
      expect({
        'beranda': home.expense,
        'riwayat': history.totalExpense,
        'kategori': chart.fold<int>(0, (s, i) => s + i.totalAmount),
        'laporan': report.totalExpense,
      }, {
        'beranda': 170000,
        'riwayat': 170000,
        'kategori': 170000,
        'laporan': 170000,
      });
    });

    test('K2 "Bulan Ini" di Kategori = "Bulan Ini" di Laporan saat ada transaksi bertanggal nanti', () async {
      await _wallet('w1');
      await _category('makan');
      final lastDay = DateTime(_now.year, _now.month + 1, 0);
      if (!lastDay.isAfter(_today)) return markTestSkipped('hari terakhir bulan');
      await _insert([
        _txRow('expense', 50000, _now, category: 'makan'),
        _txRow('expense', 200000, lastDay, category: 'makan'),
      ]);
      final c = _container();
      final chart = await _value(c, categoryChartDataProvider);
      final report = await _value(c, reportDataProvider);
      expect(chart.fold<int>(0, (s, i) => s + i.totalAmount), report.totalExpense);
    });

    test('K3 Total Saldo "Per hari ini" tidak memuat transaksi bertanggal bulan depan', () async {
      await _wallet('w1', opening: 1000000);
      await _insert([_txRow('income', 5000000, DateTime(_now.year, _now.month + 1, 1))]);
      final c = _container();
      await _value(c, walletsProvider);
      c.listen(budgetMonthEndEstimateProvider, (_, __) {});
      await _value(c, currentMonthBudgetSummaryProvider);
      await _idle();
      expect(c.read(totalActiveBalanceProvider), 1000000);
      expect(c.read(budgetMonthEndEstimateProvider), 1000000);
    });

    test('K4 daftar Beranda memuat semua transaksi hari itu (>100)', () async {
      await _wallet('w1');
      await _insert([for (var i = 0; i < 120; i++) _txRow('expense', 1000, _today.add(Duration(minutes: i)))]);
      final c = _container();
      final list = await _value(c, transactionsProvider);
      final sum = await _value(c, dailySummaryProvider);
      expect(sum.expense, 120000);
      expect(list.length, 120);
    });
  });

  group('Laporan', () {
    (String, String) range(ReportPeriod p) => (p.startKey, p.endKey);

    test('L1 "3 Bulan" di bulan Maret dibandingkan dengan periode tepat sebelumnya, seperti bulan lain', () {
      // November: 1 Sep-15 Nov dibandingkan dengan 76 hari tepat sebelumnya.
      expect(range(ReportPeriod.last3Months(DateTime(2026, 11, 15)).previous),
          ('2026-06-17', '2026-08-31'));
      expect(ReportPeriod.last3Months(DateTime(2027, 3, 15)).previous.endKey, '2026-12-31');
    });

    test('L2 "Tahun Ini" di bulan Januari dibandingkan dengan tahun lalu, seperti bulan lain', () {
      expect(range(ReportPeriod.thisYear(DateTime(2027, 2, 20)).previous), ('2026-01-01', '2026-02-20'));
      expect(range(ReportPeriod.thisYear(DateTime(2027, 1, 20)).previous), ('2026-01-01', '2026-01-20'));
    });

    test('L3 rata-rata per hari hanya membagi hari yang sudah lewat', () {
      final data = ReportData.compute(
        period: ReportPeriod(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31)),
        transactions: [
          TransactionModel(
            id: 'a',
            type: TransactionType.expense,
            amount: 310000,
            occurredAt: DateTime(2026, 12, 5),
            localDate: '2026-12-05',
            createdAt: DateTime(2026, 12, 5),
            updatedAt: DateTime(2026, 12, 5),
          ),
        ],
        previousTransactions: const [],
        generatedAt: DateTime(2026, 12, 10),
      );
      expect(data.averageDailyExpense, 31000);
    });
  });

  group('Beranda (layar)', () {
    _appTest('B1 "Catat" memakai jam sekarang, bukan jam saat aplikasi dibuka', (t) async {
      await _launch(t);
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
      await t.tap(find.text('Catat').hitTestable());
      await _settle(t);
      final sheet = t.widget<TransactionFormSheet>(find.byType(TransactionFormSheet));
      final at = sheet.initialDate ?? DateTime.now();
      expect(DateTime.now().difference(at).inSeconds, lessThan(3));
    });

    _appTest('B2 kartu kuota tidak berjudul "Kuota Bulan Ini" saat membuka tanggal bulan lain', (t) async {
      await t.runAsync(() => _budget('b1', name: 'Makan'));
      final c = await _launch(t);
      expect(find.text('Kuota Bulan Ini'), findsOneWidget);
      final other = DateTime(_now.year, _now.month - 1, 15);
      c.read(selectedTransactionDateProvider.notifier).state = other;
      c.read(selectedDateForBudgetsProvider.notifier).state = other;
      await _settle(t);
      expect(c.read(budgetMonthSummaryProvider).totalLimit,
          25000 * DateTime(_now.year, _now.month, 0).day);
      expect(find.text('Kuota Bulan Ini'), findsNothing);
    });

    _appTest('B3 pemilih tanggal tidak crash setelah melewati batas 2035', (t) async {
      final c = await _launch(t);
      c.read(selectedTransactionDateProvider.notifier).state = DateTime(2035, 1, 1);
      await _settle(t);
      await t.tap(find.byTooltip('Hari Berikutnya'));
      await _settle(t);
      await t.tap(find.byIcon(Icons.calendar_today_outlined).first);
      await _settle(t);
      expect(t.takeException(), isNull);
    });
  });

  group('Riwayat (layar)', () {
    ScrollPosition position(WidgetTester t, Type screen) => t
        .state<ScrollableState>(find
            .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
            .first)
        .position;

    _appTest('R1 posisi gulir bertahan saat data dimuat ulang (edit/hapus/sinkron)', (t) async {
      await t.runAsync(() async {
        await _wallet('w1');
        await _insert([
          for (var i = 0; i < 60; i++) _txRow('expense', 1000, _today.subtract(Duration(days: i))),
        ]);
      });
      final c = await _launch(t);
      await _tab(t, 'Riwayat');
      await t.drag(find.byType(CustomScrollView).hitTestable(), const Offset(0, -1500));
      await _settle(t);
      final before = position(t, HistoryScreen).pixels;
      expect(before, greaterThan(1000));
      // yang dilakukan simpan/hapus transaksi dan setiap sinkronisasi latar
      c.read(transactionsVersionProvider.notifier).state++;
      await _settle(t);
      expect(position(t, HistoryScreen).pixels, closeTo(before, 1));
    });

    _appTest('R2 transaksi paling lama bisa dicapai walau ada lebih dari 300', (t) async {
      await t.runAsync(() async {
        await _wallet('w1');
        await _insert([
          for (var i = 0; i < 310; i++)
            _txRow('expense', 1000, _today.subtract(Duration(minutes: i * 5))),
          _txRow('expense', 1000, _today.subtract(const Duration(days: 400)), note: 'paling lama'),
        ]);
      });
      await _launch(t);
      await _tab(t, 'Riwayat');
      final p = position(t, HistoryScreen);
      for (var i = 0; i < 60; i++) {
        final at = p.pixels;
        p.jumpTo(p.maxScrollExtent);
        await _settle(t, 60);
        if (p.pixels == at) break;
      }
      expect(find.textContaining('paling lama'), findsOneWidget);
    });

    _appTest('R3 geser-hapus tidak melempar exception dan menghapus barisnya', (t) async {
      await t.runAsync(() async {
        await _wallet('w1');
        await _insert([
          _txRow('expense', 11000, _now, id: 'a', note: 'baris a'),
          _txRow('expense', 12000, _now.subtract(const Duration(minutes: 1)), id: 'b', note: 'baris b'),
        ]);
      });
      await _launch(t);
      await _tab(t, 'Riwayat');
      await t.drag(find.byKey(const Key('tx_a')), const Offset(-380, 0));
      await _settle(t);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await _settle(t, 600);
      await _settle(t, 600);
      expect(t.takeException(), isNull);
      expect(find.textContaining('baris a'), findsNothing);
      expect(find.textContaining('baris b'), findsOneWidget);
    });
  });

  group('Kategori (layar)', () {
    CategoryChartItem item(String id, int amount, int total) => CategoryChartItem(
          categoryId: id,
          categoryName: id,
          categoryIcon: 'food',
          categoryColor: '#0A0A0A',
          type: CategoryType.expense,
          totalAmount: amount,
          transactionCount: 1,
          percentage: amount / total,
        );

    Future<void> pumpPie(WidgetTester t, List<CategoryChartItem> items) async {
      t.view.physicalSize = const Size(400, 3000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          categoriesProvider.overrideWith(
            () => _FixedCategories(['a', 'b', 'c', 'Makan', 'Transport', 'Besar', 'Kecil']),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: SingleChildScrollView(child: CategoryPieChart(items: items))),
        ),
      ));
      await t.pumpAndSettle();
    }

    Color rowColor(WidgetTester t, String name) {
      final row = find.ancestor(of: find.text(name), matching: find.byType(Row)).first;
      return t.widget<Icon>(find.descendant(of: row, matching: find.byType(Icon)).first).color!;
    }

    testWidgets('C1 persentase kategori berjumlah 100,0%', (t) async {
      await pumpPie(t, [for (final id in ['a', 'b', 'c']) item(id, 1000, 3000)]);
      final sum = t
          .widgetList<Text>(find.textContaining('%'))
          .map((w) => double.parse(w.data!.replaceAll('%', '').replaceAll(',', '.')))
          .fold<double>(0, (a, b) => a + b);
      expect(sum, closeTo(100, 0.04));
    });

    testWidgets('C2 warna kategori tetap sama walau peringkatnya berubah antar periode', (t) async {
      await pumpPie(t, [item('Makan', 800, 1000), item('Transport', 200, 1000)]);
      final before = rowColor(t, 'Makan');
      expect(before, isNot(rowColor(t, 'Transport')));
      await pumpPie(t, [item('Transport', 800, 1000), item('Makan', 200, 1000)]);
      expect(rowColor(t, 'Makan'), before);
    });

    test('C3 13 kategori mendapat 13 warna berbeda', () async {
      final c = ProviderContainer(overrides: [
        categoriesProvider.overrideWith(() => _FixedCategories([for (var i = 0; i < 13; i++) 'k$i'])),
      ]);
      addTearDown(c.dispose);
      await c.read(categoriesProvider.future);
      final swatches = c.read(categorySwatchesProvider).values;
      expect({for (final s in swatches) s.light}.length, 13);
      expect({for (final s in swatches) s.dark}.length, 13);
    });

    testWidgets('C4 irisan kecil (0,5%) tetap tergambar di donat', (t) async {
      await pumpPie(t, [item('Besar', 995, 1000), item('Kecil', 5, 1000)]);
      final donut = find.descendant(
        of: find.byType(CategoryPieChart),
        matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter != null && w.size == const Size(240, 240)),
      );
      expect(donut, findsOneWidget);
      // Irisan bersudut bulat digambar sebagai path, satu per kategori.
      expect(donut, paints..path()..path());
    });

    testWidgets('C5 kategori kecil tidak ditulis 0.0%', (t) async {
      await pumpPie(t, [item('Besar', 9999, 10000), item('Kecil', 1, 10000)]);
      expect(find.text('0.0%'), findsNothing);
      expect(find.text('0,0%'), findsNothing);
      expect(find.text('<0,1%'), findsOneWidget);
    });

    _appTest('C6 baris kategori yang dibuka tidak tertutup sendiri saat sinkron latar', (t) async {
      await t.runAsync(() async {
        await _wallet('w1');
        await _category('makan', name: 'Makan Siang');
        await _insert([_txRow('expense', 25000, _now, category: 'makan', note: 'bakso urat')]);
      });
      final c = await _launch(t, size: const Size(400, 1600));
      await _tab(t, 'Kategori');
      await t.tap(find.text('Makan Siang').hitTestable().first);
      await _settle(t, 500);
      expect(find.text('bakso urat'), findsOneWidget);
      c.read(transactionsVersionProvider.notifier).state++;
      await _settle(t, 500);
      expect(find.text('bakso urat'), findsOneWidget);
    });

    _appTest('C7 "Lihat semua" membuka Riwayat dengan filter yang cocok lalu Reset melepas semuanya', (t) async {
      await t.runAsync(() async {
        await _wallet('w1');
        await _category('makan', name: 'Makan Siang');
        await _insert([
          for (var i = 0; i < 12; i++)
            _txRow('expense', 1000, _today.add(Duration(minutes: i)), category: 'makan'),
          _txRow('expense', 1000, _today, note: 'lain'),
          _txRow('income', 1000, _today),
        ]);
      });
      final c = await _launch(t, size: const Size(800, 2400));
      await _tab(t, 'Kategori');
      await t.tap(find.text('Makan Siang').hitTestable().first);
      await _settle(t, 500);
      await t.tap(find.text('Lihat semua 12 transaksi'));
      await _settle(t, 600);
      expect(find.text('12 Transaksi'), findsOneWidget);
      expect(c.read(historyFilterProvider).activeFilterCount, 3);
      await t.tap(find.text('Reset').hitTestable());
      await _settle(t, 600);
      expect(c.read(historyFilterProvider).hasActiveFilter, isFalse);
      expect(find.text('14 Transaksi'), findsOneWidget);
    });
  });

  group('Tata letak 360x640', () {
    Future<void> seed({required int unit, int wallets = 3}) async {
      for (var i = 0; i < wallets; i++) {
        await _wallet('w$i', name: ['Tunai', 'BCA Tabungan', 'GoPay'][i % 3] + (i > 2 ? ' $i' : ''), opening: unit * 9);
      }
      for (final n in ['Makanan & Minuman Harian', 'Transportasi', 'Belanja']) {
        await _category(n, name: n);
      }
      await _category('Gaji Bulanan', name: 'Gaji Bulanan', type: 'income');
      await _budget('b1', name: 'Makan', limit: unit ~/ 20);
      await _budget('b2', name: 'Kos', limit: unit, period: 'monthly');
      await _insert([
        _txRow('income', unit * 8, _now, wallet: 'w0', category: 'Gaji Bulanan', note: 'gaji'),
        for (var i = 0; i < 14; i++)
          _txRow('expense', unit ~/ 3 + i, _today.add(Duration(minutes: i)),
              wallet: 'w1',
              category: ['Makanan & Minuman Harian', 'Transportasi', 'Belanja'][i % 5 % 3],
              budget: i.isEven ? 'b2' : 'b1',
              note: 'catatan panjang sekali untuk transaksi ini nomor $i'),
        _txRow('transfer', unit, _now, src: 'w1', dst: 'w0'),
      ]);
    }

    const screens = [
      'Beranda',
      'Riwayat',
      'Filter Riwayat',
      'Kategori donat',
      'Kategori batang',
      'Kategori kelola',
      'Laporan',
    ];

    Future<void> open(WidgetTester t, String screen) async {
      // Gulir pelan sampai bawah dan pastikan [data] benar-benar sempat tampil,
      // supaya layar kosong tidak dianggap lulus.
      Future<void> scrollAll(List<String> data) async {
        final seen = <String>{};
        void look() {
          seen.addAll(data.where((d) => find.textContaining(d).evaluate().isNotEmpty));
        }

        look();
        for (var i = 0; i < 10; i++) {
          await t.dragFrom(const Offset(180, 420), const Offset(0, -220));
          await _settle(t, 40);
          look();
        }
        expect(data.toSet().difference(seen), isEmpty, reason: 'data tidak tampil di $screen');
      }

      switch (screen) {
        case 'Beranda':
          await scrollAll(['Kuota Bulan Ini', 'catatan panjang']);
        case 'Riwayat':
          await _tab(t, 'Riwayat');
          await scrollAll(['16 Transaksi', 'catatan panjang']);
        case 'Filter Riwayat':
          await _tab(t, 'Riwayat');
          await t.tap(find.byIcon(Icons.tune_rounded).hitTestable().first);
          await _settle(t);
          expect(find.textContaining('BCA Tabungan'), findsWidgets);
        case 'Kategori donat' || 'Kategori batang':
          await _tab(t, 'Kategori');
          if (screen == 'Kategori batang') {
            await t.tap(find.byIcon(Icons.bar_chart_rounded).hitTestable().first);
            await _settle(t);
          }
          final row = find.text('Makanan & Minuman Harian').hitTestable();
          for (var i = 0; i < 12 && row.evaluate().isEmpty; i++) {
            await t.dragFrom(const Offset(180, 420), const Offset(0, -120));
            await _settle(t, 40);
          }
          await t.tap(row.last);
          await _settle(t, 400);
          await scrollAll(['catatan panjang']);
        case 'Kategori kelola':
          await _tab(t, 'Kategori');
          await t.tap(find.text('Kelola Kategori').hitTestable().first);
          await _settle(t);
          final more = find.byIcon(Icons.more_vert_rounded).hitTestable();
          for (var i = 0; i < 12 && more.evaluate().isEmpty; i++) {
            await t.dragFrom(const Offset(180, 420), const Offset(0, -120));
            await _settle(t, 40);
          }
          await t.tap(more.first);
          await _settle(t);
        case 'Laporan':
          await t.tap(find.byTooltip('Laporan'));
          await _settle(t, 600);
          await scrollAll(['Pengeluaran per Kategori', 'Makanan & Minuman Harian']);
      }
    }

    for (final (wallets, scale) in const [(3, 1.0), (8, 1.0), (12, 1.0), (12, 1.3)]) {
      _appTest('J tombol "Terapkan" di filter Riwayat bisa diketuk: $wallets dompet, teks $scale', (t) async {
        final old = FlutterError.onError;
        FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
        try {
          await t.runAsync(() => seed(unit: 1000000, wallets: wallets));
          await _launch(t, size: const Size(360, 640), textScale: scale);
          await open(t, 'Filter Riwayat');
        } finally {
          FlutterError.onError = old;
        }
        expect(find.textContaining('Terapkan').hitTestable(), findsOneWidget);
      });
    }

    _appTest('J tombol grafik batang bisa diketuk: teks 1.3', (t) async {
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
      try {
        await t.runAsync(() => seed(unit: 1000000));
        await _launch(t, size: const Size(360, 640), textScale: 1.3);
        await _tab(t, 'Kategori');
      } finally {
        FlutterError.onError = old;
      }
      expect(find.byIcon(Icons.bar_chart_rounded), findsOneWidget);
      expect(find.byIcon(Icons.bar_chart_rounded).hitTestable(), findsOneWidget);
    });

    // (nama, satuan nominal, skala teks, gelap, jumlah dompet)
    const cases = [
      ('nominal jutaan, teks 1.0', 1000000, 1.0, false, 3),
      ('nominal jutaan, teks 1.3', 1000000, 1.3, true, 3),
      ('nominal jutaan, teks 1.5', 1000000, 1.5, false, 3),
      ('nominal ratusan miliar, teks 1.0', 100000000000, 1.0, true, 3),
      ('nominal ratusan miliar, teks 1.3', 100000000000, 1.3, false, 3),
      ('12 dompet, teks 1.3', 1000000, 1.3, false, 12),
    ];
    for (final (name, unit, scale, dark, wallets) in cases) {
      for (final screen in screens) {
        if (wallets == 12 && screen != 'Filter Riwayat') continue;
        _appTest('T $screen: $name', (t) async {
          final overflows = <String>{};
          final old = FlutterError.onError;
          FlutterError.onError = (d) {
            final text = d.toString();
            if (!text.contains('overflowed')) return old?.call(d);
            final where = RegExp(r'(\w+\.dart:\d+)').allMatches(text).map((m) => m[1]).firstWhere(
                (f) => !f!.startsWith('flex') && !f.startsWith('debug') && !f.startsWith('object'),
                orElse: () => '?');
            overflows.add('$where ${RegExp(r'overflowed by .*').firstMatch(text)?[0]}');
          };
          try {
            await t.runAsync(() => seed(unit: unit, wallets: wallets));
            await _launch(t, size: const Size(360, 640), textScale: scale, dark: dark);
            await open(t, screen);
          } finally {
            FlutterError.onError = old;
          }
          expect(overflows, isEmpty);
        });
      }
    }
  });
}
