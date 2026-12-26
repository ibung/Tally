// Audit area "core": database, model, repository, dan provider.
// Memakai SQLite sungguhan (sqflite ffi). Tes di sini GAGAL selama cacatnya
// belum diperbaiki, kecuali yang diberi awalan [penjaga]: tes itu lulus hari ini
// dan menjaga agar perbaikan yang terlalu polos tidak menimbulkan cacat baru.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_form_sheet.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/dashboard/presentation/dashboard_screen.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_form_sheet.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/shared/repositories/category_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

const _ts = '2026-01-01T00:00:00.000';

late Directory _tmp;

Future<Database> get _db => DatabaseHelper.instance.database;

String _d(DateTime d) => DateFormatter.toLocalDate(d);

DateTime get _today {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Mengosongkan data bawaan lalu membuat dompet A & B, kategori, dan kuota.
Future<void> _seed() async {
  final db = await _db;
  await db.delete('transactions');
  await db.delete('wallets');
  await db.delete('categories');
  await _wallet('A', opening: 1000000);
  await _wallet('B', opening: 500000);
  await _category('makan');
  await _category('gaji', type: 'income');
}

Future<void> _wallet(String id, {int opening = 0, bool archived = false}) async {
  await (await _db).insert('wallets', {
    'id': id,
    'name': 'Dompet $id',
    'type': 'cash',
    'opening_balance': opening,
    'is_archived': archived ? 1 : 0,
    'created_at': _ts,
    'updated_at': _ts,
  });
}

Future<void> _category(String id, {String type = 'expense'}) async {
  await (await _db).insert('categories', {
    'id': id,
    'name': 'Kategori $id',
    'type': type,
    'icon': 'other',
    'is_archived': 0,
    'created_at': _ts,
    'updated_at': _ts,
  });
}

Future<void> _budget(String id, int limit, String start, {String period = 'daily', String? end}) async {
  await (await _db).insert('daily_budgets', {
    'id': id,
    'name': 'Kuota $id',
    'daily_limit': limit,
    'start_date': start,
    'end_date': end,
    'period': period,
    'is_active': 1,
    'created_at': _ts,
    'updated_at': _ts,
  });
}

Future<void> _tx(
  String id,
  String type,
  int amount, {
  String? date,
  String? wallet,
  String? from,
  String? to,
  String? category,
  String? budget,
  String? note,
  String? occurredAt,
  String? createdAt,
}) async {
  final d = date ?? _d(_today);
  await (await _db).insert('transactions', {
    'id': id,
    'type': type,
    'amount': amount,
    'wallet_id': wallet,
    'source_wallet_id': from,
    'destination_wallet_id': to,
    'category_id': category,
    'budget_id': budget,
    'occurred_at': occurredAt ?? '${d}T12:00:00.000',
    'local_date': d,
    'note': note,
    'created_at': createdAt ?? '${d}T12:00:00.000',
    'updated_at': createdAt ?? '${d}T12:00:00.000',
  });
}

Future<int> _balance(String id) => WalletRepository().getWalletBalance(id);

Future<TransactionModel?> _getTx(String id) => TransactionRepository().getById(id);

/// Memberi waktu refresh yang tidak di-await untuk selesai.
Future<void> _idle([int ms = 150]) => Future<void>.delayed(Duration(milliseconds: ms));

/// Menunggu [ready] (maks. 5 detik) agar tes tidak bergantung pada kecepatan mesin.
/// Tidak gagal sendiri: `expect` sesudahnya yang memutuskan.
Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await _idle(50);
  }
}

class _BrokenTxRepo extends TransactionRepository {
  @override
  Future<int> insert(TransactionModel transaction) async => throw Exception('database_closed');
}

class _BrokenWalletRepo extends WalletRepository {
  @override
  Future<List<WalletModel>> getAll({bool includeArchived = false}) async =>
      throw Exception('gagal dibaca');
}

/// Rumus usulan: total kuota yang masih akan dipakai mulai [today] s/d akhir bulan,
/// dihitung per hari. [spentByDay] = pengeluaran per tanggal (1..31) bulan itu.
int _pendingPerDay({
  required int limit,
  required DateTime start,
  required DateTime today,
  required Map<int, int> spentByDay,
}) {
  final last = DateTime(today.year, today.month + 1, 0).day;
  var pending = 0;
  for (var d = today.day; d <= last; d++) {
    if (DateTime(today.year, today.month, d).isBefore(start)) continue;
    pending += math.max(0, limit - (spentByDay[d] ?? 0));
  }
  return pending;
}

/// Rumus usulan pemimpin audit (dengan batas atas sisa rencana bulanan).
int _pendingWithCap({
  required int limit,
  required DateTime start,
  required DateTime today,
  required Map<int, int> spentByDay,
}) {
  final last = DateTime(today.year, today.month + 1, 0).day;
  final from = start.isAfter(DateTime(today.year, today.month, 1)) ? start.day : 1;
  final plan = limit * (last - from + 1);
  final spent = spentByDay.values.fold<int>(0, (a, b) => a + b);
  return math.min(
    math.max(0, plan - spent),
    limit * (last - today.day) + math.max(0, limit - (spentByDay[today.day] ?? 0)),
  );
}

// ── Harness widget ─────────────────────────────────────────────────────────

Future<void> _settle(WidgetTester t, [int ms = 300]) async {
  await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

/// Menjalankan [body] terhadap satu layar kosong; [prepare] mengisi database dulu.
void _uiTest(
  String name, {
  required Future<void> Function() prepare,
  required Future<void> Function(WidgetTester t, BuildContext context) body,
  Widget? home,
  List<Override> overrides = const [],
}) {
  testWidgets(name, (t) async {
    t.view.physicalSize = const Size(900, 2200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    try {
      await t.runAsync(prepare);
      late BuildContext ctx;
      await t.pumpWidget(ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: home ??
              Scaffold(
                body: Consumer(builder: (c, ref, _) {
                  // Jaga provider tetap hidup, seperti tab di aplikasi
                  ref.watch(walletsProvider);
                  ref.watch(categoriesProvider);
                  ref.watch(budgetsProvider);
                  ref.watch(transactionsProvider);
                  ctx = c;
                  return const SizedBox.expand();
                }),
              ),
        ),
      ));
      await _settle(t, 500);
      if (home != null) ctx = t.element(find.byWidget(home));
      await body(t, ctx);
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(seconds: 11));
      await t.runAsync(() => DatabaseHelper.instance.closeDatabase());
    }
  });
}

/// Menekan tombol simpan lalu menunggu sheet benar-benar tertutup.
Future<void> _tapSave(WidgetTester t) async {
  final btn = find.widgetWithText(ElevatedButton, 'Simpan Perubahan');
  await t.ensureVisible(btn);
  await t.pump();
  await t.tap(btn);
  final sheet = find.byType(BottomSheet);
  for (var i = 0; i < 60 && sheet.evaluate().isNotEmpty; i++) {
    await _settle(t, 200);
  }
  expect(sheet, findsNothing, reason: 'form tidak tertutup setelah disimpan');
  await _settle(t, 300);
}

void main() {
  late ProviderContainer c;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_audit_core_');
    await databaseFactory.setDatabasesPath(_tmp.path);
    c = ProviderContainer();
  });

  tearDown(() async {
    c.dispose();
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// Tes provider/repository dengan database siap pakai dan ditutup rapi.
  void dbTest(String name, Future<void> Function() body) {
    test(name, () async {
      await _seed();
      try {
        await body();
      } finally {
        await _idle();
        await DatabaseHelper.instance.closeDatabase();
      }
    });
  }

  group('1. updateTransaction tidak bisa mengosongkan field', () {
    Future<void> update(
      String id,
      TransactionType type,
      int amount, {
      String? wallet,
      String? from,
      String? to,
      String? category,
      String? budget,
      String? note,
    }) =>
        c.read(transactionsProvider.notifier).updateTransaction(
              id: id,
              type: type,
              amount: amount,
              walletId: wallet,
              sourceWalletId: from,
              destinationWalletId: to,
              categoryId: category,
              budgetId: budget,
              occurredAt: DateTime.now(),
              note: note,
            );

    dbTest('memilih "Tanpa Kuota" melepas kuota dari transaksi', () async {
      await _budget('food', 25000, _d(DateTime(_today.year, _today.month, 1)));
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', budget: 'food');

      await update('t', TransactionType.expense, 20000, wallet: 'A', category: 'makan');

      expect((await _getTx('t'))!.budgetId, isNull);
      final food = (await BudgetRepository().getAll(forLocalDate: _d(_today))).single;
      expect(food.spent, 0);
    });

    dbTest('mengosongkan catatan benar-benar menghapus catatan', () async {
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', note: 'salah tulis');
      await update('t', TransactionType.expense, 20000, wallet: 'A', category: 'makan', note: '  ');
      expect((await _getTx('t'))!.note, isNull);
    });

    dbTest('pengeluaran -> transfer tidak menyisakan dompet/kategori/kuota lama', () async {
      await _budget('food', 25000, _d(_today));
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', budget: 'food');
      await update('t', TransactionType.transfer, 20000, from: 'A', to: 'B');
      final tx = (await _getTx('t'))!;
      expect([tx.walletId, tx.categoryId, tx.budgetId], [null, null, null]);
    });

    dbTest('transfer A->B diubah jadi pengeluaran A, lalu B dihapus: pengeluaran A tetap ada',
        () async {
      await _tx('t', 'transfer', 100000, from: 'A', to: 'B');
      await update('t', TransactionType.expense, 100000, wallet: 'A', category: 'makan');
      expect(await _balance('A'), 900000);

      await WalletRepository().delete('B');

      expect(await _getTx('t'), isNotNull, reason: 'pengeluaran milik A ikut terhapus');
      expect(await _balance('A'), 900000);
    });
  });

  group('2 & 6. Tanggal mulai dan siklus kuota', () {
    dbTest('harian diubah jadi bulanan: tanggal mulai baru tersimpan', () async {
      final tenth = DateTime(_today.year, _today.month, 10);
      final first = DateTime(_today.year, _today.month, 1);
      await _budget('kos', 40000, _d(tenth));
      await c.read(budgetsProvider.future);

      // Yang dikirim BudgetFormSheet saat periode diganti ke Bulanan
      await c.read(budgetsProvider.notifier).updateBudget(
            id: 'kos',
            name: 'Kos',
            dailyLimit: 1200000,
            period: BudgetPeriod.monthly,
            startDate: _d(first),
            endDate: _d(DateTime(_today.year, _today.month + 1, 0)),
          );

      final row = (await (await _db).query('daily_budgets')).single;
      expect(row['start_date'], _d(first));
      final kos = (await c.read(budgetsProvider.future)).single;
      expect(kos.startDate, _d(first), reason: 'kartu memakai siklus tgl 10 s/d 9');
    });

    dbTest('bulanan diubah jadi harian: tanggal akhir lama dihapus', () async {
      await _budget('x', 1200000, '2026-10-01', period: 'monthly', end: '2026-10-31');
      await c.read(budgetsProvider.future);
      await c.read(budgetsProvider.notifier).updateBudget(
            id: 'x',
            name: 'X',
            dailyLimit: 40000,
            period: BudgetPeriod.daily,
            startDate: _d(_today),
          );
      final row = (await (await _db).query('daily_budgets')).single;
      expect(row['end_date'], isNull);
      expect(row['start_date'], _d(_today));
    });

    dbTest('kuota bulanan mulai tgl 10: "Terpakai" di kartu = di ringkasan bulan', () async {
      await _budget('kos', 1200000, '2026-10-10', period: 'monthly', end: '2026-10-31');
      await _tx('n', 'expense', 300000, date: '2026-12-05', wallet: 'A', budget: 'kos');
      await _tx('d', 'expense', 100000, date: '2026-12-15', wallet: 'A', budget: 'kos');

      final onThe20th = (await BudgetRepository().getAll(forLocalDate: '2026-12-20')).single;
      expect(onThe20th.monthSpent, 400000);
      expect(onThe20th.spent, onThe20th.monthSpent);
    });

    test('mulai tgl 29/30/31: satu hari tidak masuk ke dua siklus sekaligus', () {
      for (final day in [29, 30, 31]) {
        var date = DateTime(2027, 1, 1);
        DateTime? prevStart, prevEnd;
        while (date.isBefore(DateTime(2027, 7, 1))) {
          final cy = DailyBudgetModel.calculateActiveCycle(
            period: BudgetPeriod.monthly,
            targetDate: date,
          );
          if (prevStart != null && cy.startDate != prevStart) {
            expect(cy.startDate.isAfter(prevEnd!), isTrue,
                reason: 'mulai tgl $day: siklus ${_d(prevStart)}..${_d(prevEnd)} dan '
                    '${_d(cy.startDate)}..${_d(cy.endDate!)} tumpang tindih');
          }
          prevStart = cy.startDate;
          prevEnd = cy.endDate;
          date = DateTime(date.year, date.month, date.day + 1);
        }
      }
    });

    _uiTest(
      '[penjaga] mengganti nama kuota harian tidak menggeser tanggal mulainya',
      prepare: () async {
        await _seed();
        await _budget('food', 25000, '2026-01-01');
      },
      body: (t, ctx) async {
        final b = (await t.runAsync(() => BudgetRepository().getAll(forLocalDate: _d(_today))))!;
        BudgetFormSheet.show(ctx, budget: b.single);
        await _settle(t);
        await t.enterText(find.byType(TextFormField).first, 'Makan Siang');
        await _tapSave(t);
        final row = (await t.runAsync(() async => (await _db).query('daily_budgets')))!.single;
        expect(row['name'], 'Makan Siang');
        expect(row['start_date'], '2026-01-01');
      },
    );
  });

  group('3. Hapus dompet', () {
    dbTest('menghapus dompet A tidak mengubah saldo dompet B', () async {
      await _tx('t', 'transfer', 200000, from: 'A', to: 'B');
      expect(await _balance('B'), 700000);
      await WalletRepository().delete('A');
      expect(await _balance('B'), 700000);
    });

    dbTest('hapus dompet bersifat atomik', () async {
      await _tx('t', 'expense', 50000, wallet: 'A', category: 'makan');
      await (await _db).execute(
          "CREATE TRIGGER gagal BEFORE DELETE ON wallets BEGIN SELECT RAISE(ABORT, 'x'); END");
      await expectLater(WalletRepository().delete('A'), throwsA(anything));
      expect(await _getTx('t'), isNotNull, reason: 'dompet masih ada tapi transaksinya hilang');
    });

    dbTest('Beranda, Riwayat, dan Kuota ikut diperbarui setelah dompet dihapus', () async {
      await _budget('food', 25000, _d(DateTime(_today.year, _today.month, 1)));
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', budget: 'food');
      c.listen(historyTransactionsProvider, (_, __) {});
      c.listen(dailySummaryProvider, (_, __) {});
      expect(await c.read(historyTransactionsProvider.future), hasLength(1));
      expect(await c.read(transactionsProvider.future), hasLength(1));
      expect((await c.read(budgetsProvider.future)).single.monthSpent, 20000);
      await c.read(walletsProvider.future);

      await c.read(walletsProvider.notifier).deleteWallet('A');
      await _until(() =>
          (c.read(historyTransactionsProvider).valueOrNull?.isEmpty ?? false) &&
          (c.read(transactionsProvider).valueOrNull?.isEmpty ?? false) &&
          c.read(budgetsProvider).valueOrNull?.single.monthSpent == 0 &&
          c.read(dailySummaryProvider).valueOrNull?.expense == 0);

      expect(c.read(transactionsProvider).value, isEmpty, reason: 'Beranda');
      expect(c.read(historyTransactionsProvider).value, isEmpty, reason: 'Riwayat');
      expect(c.read(budgetsProvider).value!.single.monthSpent, 0, reason: 'Kuota');
      expect(c.read(dailySummaryProvider).value!.expense, 0, reason: 'Pengeluaran hari ini');
    });
  });

  group('4. Nama lama tertinggal di Riwayat & Beranda', () {
    Future<void> check(Future<void> Function() change, String? Function(TransactionModel) field,
        String? expected) async {
      await _budget('food', 25000, _d(_today));
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', budget: 'food');
      c.listen(historyTransactionsProvider, (_, __) {});
      await c.read(historyTransactionsProvider.future);
      await c.read(transactionsProvider.future);
      await c.read(categoriesProvider.future);
      await c.read(walletsProvider.future);
      await c.read(budgetsProvider.future);
      await change();
      bool ok(AsyncValue<List<TransactionModel>> v) =>
          v.hasValue && v.value!.isNotEmpty && field(v.value!.single) == expected;
      await _until(
          () => ok(c.read(historyTransactionsProvider)) && ok(c.read(transactionsProvider)));
      expect(field(c.read(historyTransactionsProvider).value!.single), expected, reason: 'Riwayat');
      expect(field(c.read(transactionsProvider).value!.single), expected, reason: 'Beranda');
    }

    dbTest('ganti nama kategori', () => check(
          () => c.read(categoriesProvider.notifier).updateCategory(
              id: 'makan', name: 'Kuliner', type: CategoryType.expense),
          (t) => t.categoryName,
          'Kuliner',
        ));
    dbTest('hapus kategori', () => check(
          () => c.read(categoriesProvider.notifier).deleteCategory('makan'),
          (t) => t.categoryName,
          null,
        ));
    dbTest('ganti nama dompet', () => check(
          () => c.read(walletsProvider.notifier).updateWallet(id: 'A', name: 'BCA', type: 'bank'),
          (t) => t.walletName,
          'BCA',
        ));
    dbTest('ganti nama kuota', () => check(
          () => c.read(budgetsProvider.notifier).updateBudget(
              id: 'food', name: 'Jajan', dailyLimit: 25000),
          (t) => t.budgetName,
          'Jajan',
        ));
    dbTest('hapus kuota', () => check(
          () => c.read(budgetsProvider.notifier).deleteBudget('food'),
          (t) => t.budgetName,
          null,
        ));
  });

  group('5. Estimasi akhir bulan', () {
    dbTest('kuota hari-hari yang sudah lewat tidak lagi dikurangkan (gagal kecuali tgl 1)',
        () async {
      final first = DateTime(_today.year, _today.month, 1);
      final last = DateTime(_today.year, _today.month + 1, 0);
      await _budget('food', 25000, _d(first));
      c.listen(budgetMonthEndEstimateProvider, (_, __) {});
      await _until(() =>
          c.read(walletsProvider).hasValue &&
          c.read(currentMonthBudgetSummaryProvider).hasValue &&
          c.read(budgetMonthEndEstimateProvider) != null);
      final daysLeft = last.day - _today.day + 1; // termasuk hari ini
      expect(c.read(budgetMonthEndEstimateProvider), 1500000 - 25000 * daysLeft);
    });

    dbTest('estimasi null (bukan minus) saat saldo dompet gagal/masih dimuat', () async {
      await _budget('food', 25000, _d(DateTime(_today.year, _today.month, 1)));
      final broken = ProviderContainer(overrides: [
        walletRepositoryProvider.overrideWithValue(_BrokenWalletRepo()),
      ]);
      addTearDown(broken.dispose);
      broken.listen(budgetMonthEndEstimateProvider, (_, __) {});
      await _until(() =>
          broken.read(walletsProvider).hasError &&
          broken.read(currentMonthBudgetSummaryProvider).hasValue);
      expect(broken.read(walletsProvider).hasError, isTrue);
      expect(broken.read(currentMonthBudgetSummaryProvider).value!.totalLimit, greaterThan(0));
      expect(broken.read(budgetMonthEndEstimateProvider), isNull);
    });

    test('[referensi] rumus per hari vs rumus dengan batas atas', () {
      const limit = 25000;
      final dec1 = DateTime(2026, 12, 1);
      int perDay(DateTime start, int day, Map<int, int> s) => _pendingPerDay(
          limit: limit, start: start, today: DateTime(2026, 12, day), spentByDay: s);
      int cap(DateTime start, int day, Map<int, int> s) => _pendingWithCap(
          limit: limit, start: start, today: DateTime(2026, 12, day), spentByDay: s);

      // Sama untuk kasus-kasus ini:
      expect([perDay(dec1, 1, {}), cap(dec1, 1, {})], [775000, 775000]); // contoh README
      expect([perDay(dec1, 31, {1: 475000}), cap(dec1, 31, {1: 475000})], [25000, 25000]);
      expect([perDay(dec1, 31, {31: 40000}), cap(dec1, 31, {31: 40000})], [0, 0]);
      expect([perDay(dec1, 30, {30: 90000}), cap(dec1, 30, {30: 90000})], [25000, 25000]);
      final dec20 = DateTime(2026, 12, 20); // mulai nanti
      expect([perDay(dec20, 10, {}), cap(dec20, 10, {})], [300000, 300000]);

      // Boros di awal: 700.000 terpakai s/d tgl 9. Kartu harian tetap memberi 25.000/hari,
      // jadi pengguna yang patuh masih akan memakai 22 hari x 25.000 = 550.000.
      expect(perDay(dec1, 10, {5: 700000}), 550000);
      expect(cap(dec1, 10, {5: 700000}), 75000); // terlalu optimis 475.000

      // Pengeluaran 25.000 yang sudah dicatat untuk besok: saldo sudah berkurang,
      // jatah besok tidak boleh dikurangkan lagi.
      expect(perDay(dec1, 10, {11: 25000}), 21 * limit);
      expect(cap(dec1, 10, {11: 25000}), 22 * limit); // terhitung dua kali
    });

    dbTest('saldo "per hari ini" tidak memuat transaksi tanggal mendatang', () async {
      final nextMonth = DateTime(_today.year, _today.month + 1, 1);
      await _tx('g', 'income', 5000000, date: _d(nextMonth), wallet: 'A', category: 'gaji');
      await c.read(walletsProvider.future);
      expect(c.read(totalActiveBalanceProvider), 1500000);
    });

    dbTest('gaji tanggal 1 bulan depan tidak menaikkan estimasi akhir bulan ini', () async {
      final nextMonth = DateTime(_today.year, _today.month + 1, 1);
      await _tx('g', 'income', 5000000, date: _d(nextMonth), wallet: 'A', category: 'gaji');
      c.listen(budgetMonthEndEstimateProvider, (_, __) {});
      await _until(() =>
          c.read(walletsProvider).hasValue &&
          c.read(currentMonthBudgetSummaryProvider).hasValue &&
          c.read(budgetMonthEndEstimateProvider) != null);
      expect(c.read(budgetMonthEndEstimateProvider), 1500000);
    });
  });

  group('7. DatabaseHelper', () {
    test('[penjaga] dua pembukaan pertama bersamaan memberi satu database', () async {
      final r = await Future.wait([_db, _db, _db]);
      expect(identical(r[0], r[1]) && identical(r[1], r[2]), isTrue);
      expect(await r[0].query('wallets'), hasLength(1));
      await DatabaseHelper.instance.closeDatabase();
    });

    dbTest('dompet tunggal bersaldo awal tidak dianggap database kosong', () async {
      final db = await _db;
      await db.delete('wallets');
      await _wallet('BCA', opening: 5000000);
      expect(await DatabaseHelper.instance.isPristine(), isFalse);
    });
  });

  group('8. Koreksi saldo dikenali dari teks catatan', () {
    dbTest('pengeluaran biasa dengan catatan "biaya admin koreksi saldo" tetap dihitung', () async {
      await _budget('food', 25000, _d(DateTime(_today.year, _today.month, 1)));
      await _tx('t', 'expense', 150000,
          wallet: 'A', category: 'makan', budget: 'food', note: 'Biaya admin koreksi saldo bank');
      final sum = await TransactionRepository().getDailySummary(_d(_today));
      expect(sum.expense, 150000);
      final b = (await BudgetRepository().getAll(forLocalDate: _d(_today))).single;
      expect(b.monthSpent, 150000);
      final cat = await CategoryRepository().getCategoryBreakdown(type: CategoryType.expense);
      expect(cat.fold<int>(0, (a, i) => a + i.totalAmount), 150000);
    });

    dbTest('[penjaga] mengosongkan catatan koreksi tidak mengubahnya jadi pemasukan', () async {
      await c.read(walletsProvider.future);
      await c
          .read(walletsProvider.notifier)
          .updateWallet(id: 'A', name: 'A', type: 'cash', targetBalance: 3000000);
      final corr = (await TransactionRepository().getAll()).single;
      expect(corr.isCorrection, isTrue);
      await c.read(transactionsProvider.notifier).updateTransaction(
            id: corr.id,
            type: TransactionType.income,
            amount: corr.amount,
            walletId: 'A',
            categoryId: 'gaji',
            occurredAt: corr.occurredAt,
            note: '',
          );
      expect((await TransactionRepository().getDailySummary(_d(_today))).income, 0);
    });
  });

  group('9. Tipe kategori diubah saat sudah dipakai', () {
    _uiTest(
      'transaksi lama tetap bisa dibuka di form edit',
      prepare: () async {
        await _seed();
        await _category('lain');
        await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan');
      },
      body: (t, ctx) async {
        final container = ProviderScope.containerOf(ctx);
        await t.runAsync(() async {
          try {
            await container.read(categoriesProvider.notifier).updateCategory(
                id: 'makan', name: 'Kategori makan', type: CategoryType.income);
          } catch (_) {} // menolak perubahan juga merupakan perbaikan yang sah
        });
        await _settle(t);
        final tx = await t.runAsync(() => _getTx('t'));
        TransactionFormSheet.show(ctx, transaction: tx);
        await _settle(t);
        expect(t.takeException(), isNull);
        expect(find.text('Kategori makan'), findsOneWidget);
      },
    );
  });

  group('10. Tanggal terpilih dibekukan sejak aplikasi dibuka', () {
    _uiTest(
      'transaksi baru memakai jam sekarang, bukan jam aplikasi dibuka (gagal kecuali pukul 00.00)',
      prepare: _seed,
      overrides: [
        // Aplikasi dibuka hari ini pukul 00:00:05 dan dibiarkan di memori
        selectedTransactionDateProvider
            .overrideWith((ref) => _today.add(const Duration(seconds: 5))),
      ],
      home: const DashboardScreen(),
      body: (t, ctx) async {
        await t.tap(find.byType(FloatingActionButton));
        await _settle(t);
        expect(find.text('Tanggal & Waktu Transaksi'), findsOneWidget);
        expect(find.text(DateFormatter.formatDate(_today)), findsOneWidget);
        expect(find.text('00:00'), findsNothing);
      },
    );
  });

  group('Dompet: nominal di form', () {
    Future<List<TransactionModel>> txs(WidgetTester t) async =>
        (await t.runAsync(() => TransactionRepository().getAll()))!;

    _uiTest(
      'mengganti nama dompet bersaldo minus tidak mengubah saldonya',
      prepare: () async {
        await _seed();
        await _wallet('M', opening: -80000);
      },
      body: (t, ctx) async {
        final w = await t.runAsync(() => WalletRepository().getById('M'));
        expect(w!.currentBalance, -80000);
        WalletFormSheet.show(ctx, wallet: w);
        await _settle(t);
        await t.enterText(find.byType(TextFormField).first, 'Nama Baru');
        await _tapSave(t);
        expect(await t.runAsync(() => _balance('M')), -80000);
        expect(await txs(t), isEmpty, reason: 'koreksi +80.000 dibuat diam-diam');
      },
    );

    _uiTest(
      'transaksi yang masuk (sync) saat form terbuka tidak dibatalkan oleh koreksi',
      prepare: _seed,
      body: (t, ctx) async {
        final w = await t.runAsync(() => WalletRepository().getById('A'));
        WalletFormSheet.show(ctx, wallet: w);
        await _settle(t);
        await t.runAsync(() => _tx('dari-hp-lain', 'expense', 200000, wallet: 'A'));
        await t.enterText(find.byType(TextFormField).first, 'Nama Baru');
        await _tapSave(t);
        expect(await t.runAsync(() => _balance('A')), 800000);
      },
    );

    dbTest('koreksi yang gagal disimpan tidak dilaporkan sebagai berhasil', () async {
      final broken = ProviderContainer(overrides: [
        transactionRepositoryProvider.overrideWithValue(_BrokenTxRepo()),
      ]);
      addTearDown(broken.dispose);
      await broken.read(walletsProvider.future);
      await expectLater(
        broken
            .read(walletsProvider.notifier)
            .updateWallet(id: 'A', name: 'A', type: 'cash', targetBalance: 5000000),
        throwsA(anything),
      );
    });
  });

  group('Dompet diarsipkan', () {
    dbTest('ringkasan harian = daftar transaksi = kategori setelah dompet diarsipkan', () async {
      await _tx('t', 'expense', 50000, wallet: 'A', category: 'makan');
      await WalletRepository().archive('A');
      final list = await TransactionRepository().getAll(localDate: _d(_today));
      final cat = await CategoryRepository()
          .getCategoryBreakdown(type: CategoryType.expense, startDate: _d(_today), endDate: _d(_today));
      final day = await TransactionRepository().getDailySummary(_d(_today));
      expect(list.single.amount, 50000);
      expect(cat.single.totalAmount, 50000);
      expect(day.expense, 50000);
    });
  });

  group('SQL & nominal', () {
    dbTest('[penjaga] hapus kategori/kuota: transaksi dan totalnya tetap ada', () async {
      await _budget('food', 25000, _d(_today));
      await _tx('t', 'expense', 20000, wallet: 'A', category: 'makan', budget: 'food');
      await CategoryRepository().delete('makan');
      await BudgetRepository().delete('food');
      final tx = (await _getTx('t'))!;
      expect([tx.categoryId, tx.budgetId, tx.amount], [null, null, 20000]);
      final cat = await CategoryRepository().getCategoryBreakdown(type: CategoryType.expense);
      expect(cat.single.categoryId, kUncategorizedCategoryId);
      expect(cat.single.totalAmount, 20000);
      expect(await _balance('A'), 980000);
    });

    dbTest('nominal raksasa tidak membuat daftar dompet gagal dimuat', () async {
      final raw = CurrencyFormatter.parseInt('9' * 18);
      for (var i = 0; i < 10; i++) {
        try {
          await c.read(transactionsProvider.notifier).createTransaction(
                type: TransactionType.income,
                amount: raw,
                walletId: 'A',
                categoryId: 'gaji',
                occurredAt: DateTime.now(),
              );
        } catch (_) {} // menolak nominal juga merupakan perbaikan yang sah
      }
      await expectLater(WalletRepository().getAll(), completes);
    });

    dbTest('pencarian nama dompet menemukan transfer', () async {
      await _tx('t', 'transfer', 100000, from: 'A', to: 'B');
      expect(await TransactionRepository().getAll(searchQuery: 'Dompet B'), hasLength(1));
    });

    dbTest('karakter % dan _ dicari apa adanya', () async {
      await _tx('t1', 'expense', 1000, wallet: 'A', note: 'diskon 50% toko');
      await _tx('t2', 'expense', 1000, wallet: 'A', note: 'beli 50 telur');
      expect(await TransactionRepository().getAll(searchQuery: '50%'), hasLength(1));
    });

    dbTest('waktu transaksi sama: yang terakhir dicatat tampil paling atas', () async {
      final d = _d(_today);
      for (var i = 1; i <= 3; i++) {
        await _tx('t$i', 'expense', 1000,
            wallet: 'A', occurredAt: '${d}T08:00:00.000', createdAt: '${d}T1$i:00:00.000');
      }
      final list = await TransactionRepository().getAll(localDate: d);
      expect(list.map((t) => t.id), ['t3', 't2', 't1']);
    });
  });
}
