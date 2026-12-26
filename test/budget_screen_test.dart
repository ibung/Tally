// Layar & form Kuota dengan SQLite sungguhan (sqflite ffi).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/budgets_screen.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_form_sheet.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';

final _now = DateTime.now();
final _first = DateTime(_now.year, _now.month, 1);
late Directory _tmp;

Future<void> _settle(WidgetTester t, [int rounds = 14]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// Menjalankan [f] di zona asli sambil memompa, karena aplikasi bisa memegang kunci database.
Future<T> _db<T>(WidgetTester t, Future<T> Function(Database db) f) async {
  late Future<T> result;
  var done = false;
  await t.runAsync(() async {
    result = (() async => f(await DatabaseHelper.instance.database))().whenComplete(() => done = true);
    result.ignore();
  });
  for (var i = 0; !done && i < 200; i++) {
    await _settle(t, 2);
  }
  return (await t.runAsync(() => result)) as T;
}

Future<void> _seed(
  WidgetTester t,
  List<(String name, String period, int limit)> budgets, {
  Map<String, int> spent = const {},
  String? start,
}) =>
    _db(t, (db) async {
      final iso = DateTime(2026).toIso8601String();
      await db.update('wallets', {'opening_balance': 5000000});
      final wallet = (await db.query('wallets')).first['id'];
      for (final (name, period, limit) in budgets) {
        await db.insert('daily_budgets', {
          'id': name, 'name': name, 'period': period, 'daily_limit': limit,
          'start_date': start ?? '2026-01-01', 'is_active': 1, 'created_at': iso, 'updated_at': iso,
        });
      }
      for (final MapEntry(key: name, value: amount) in spent.entries) {
        await db.insert('transactions', {
          'id': 'tx-$name', 'type': 'expense', 'amount': amount, 'wallet_id': wallet,
          'budget_id': name, 'occurred_at': _now.toIso8601String(),
          'local_date': DateFormatter.toLocalDate(_now), 'created_at': iso, 'updated_at': iso,
        });
      }
    });

Future<List<Map<String, Object?>>> _rows(WidgetTester t, String table) =>
    _db(t, (db) => db.query(table));

Future<ProviderContainer> _open(WidgetTester t, {List<Override> overrides = const []}) async {
  await t.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: const BudgetsScreen(),
    ),
  ));
  await _settle(t);
  return ProviderScope.containerOf(t.element(find.byType(BudgetsScreen)));
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

void _test(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      try {
        await body(t);
      } finally {
        await t.pumpWidget(const SizedBox());
        await _settle(t, 4);
        await t.runAsync(() => DatabaseHelper.instance.closeDatabase());
        await t.pump(const Duration(seconds: 11));
      }
    });

void _phone(WidgetTester t, Size size, [double scale = 1]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
}

class _SlowInsert extends BudgetRepository {
  @override
  Future<int> insert(DailyBudgetModel budget) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return super.insert(budget);
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_quota_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Form', () {
    _test('ketuk simpan berkali-kali hanya membuat satu kuota', (t) async {
      _phone(t, const Size(392, 873));
      await _open(t, overrides: [budgetRepositoryProvider.overrideWithValue(_SlowInsert())]);
      await _tap(t, find.text('Tambah Kuota'));
      await t.enterText(find.byType(TextFormField).first, 'Kos');
      await t.enterText(find.byType(TextFormField).last, '1200000');
      final save = t.getCenter(find.text('Buat Kuota'));
      await t.tapAt(save);
      await t.tapAt(save);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 40));
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        if (find.byType(BudgetFormSheet).evaluate().isNotEmpty) await t.tapAt(save);
      }
      await _settle(t);
      expect(find.byType(BudgetFormSheet), findsNothing);
      expect(find.byType(BudgetsScreen), findsOneWidget);
      expect((await _rows(t, 'daily_budgets')).map((r) => r['daily_limit']), [1200000]);
    });

    _test('kuota yang sudah dihapus: alasannya tampil di dalam lembar', (t) async {
      _phone(t, const Size(392, 873));
      await _seed(t, [('Makan', 'daily', 50000)]);
      await _open(t);
      await _tap(t, find.text('Makan'));
      await _tap(t, find.text('Edit Kuota'));
      await _db(t, (db) => db.delete('daily_budgets'));
      await _tap(t, find.text('Simpan Perubahan'));
      expect(
        find.descendant(
          of: find.byType(BudgetFormSheet),
          matching: find.text('Kuota ini sudah dihapus di HP lain.'),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
    });

    _test('Harian ke Bulanan dan kembali: tanggal mulai harian tidak berubah', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Makan', 'daily', 50000)], start: '2026-02-10');
      await _open(t);
      await _tap(t, find.text('Makan'));
      await _tap(t, find.text('Edit Kuota'));
      final sheet = find.byType(BudgetFormSheet);
      Finder inSheet(String s) => find.descendant(of: sheet, matching: find.text(s));
      expect(inSheet('10 Feb 2026'), findsOneWidget);
      await _tap(t, inSheet('Bulanan'));
      expect(inSheet('Mulai dihitung'), findsNothing);
      await _tap(t, inSheet('Harian'));
      expect(inSheet('10 Feb 2026'), findsOneWidget);
      await _tap(t, find.text('Simpan Perubahan'));
      final row = (await _rows(t, 'daily_budgets')).single;
      expect([row['period'], row['start_date'], row['end_date']], ['daily', '2026-02-10', null]);
    });

    _test('Bulanan ke Harian menyimpan tanggal yang tampil di form', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Kos', 'monthly', 900000)], start: '2026-02-10');
      await _open(t);
      await _tap(t, find.text('Kos'));
      await _tap(t, find.text('Edit Kuota'));
      await _tap(t, find.descendant(of: find.byType(BudgetFormSheet), matching: find.text('Harian')));
      expect(find.text('01 Feb 2026'), findsOneWidget);
      await _tap(t, find.text('Simpan Perubahan'));
      final row = (await _rows(t, 'daily_budgets')).single;
      expect([row['period'], row['start_date']], ['daily', '2026-02-01']);
    });

    _test('mengedit kuota bulanan tidak menggeser bulan mulainya', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Kos', 'monthly', 900000)], start: '2026-02-01');
      await _open(t);
      await _tap(t, find.text('Kos'));
      await _tap(t, find.text('Edit Kuota'));
      await t.enterText(find.byType(TextFormField).last, '1000000');
      await _tap(t, find.text('Simpan Perubahan'));
      final row = (await _rows(t, 'daily_budgets')).single;
      expect([row['daily_limit'], row['start_date'], row['end_date']], [1000000, '2026-02-01', null]);
    });
  });

  group('Layar', () {
    _test('"Lebih" berbeda dari "Sisa"', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Makan', 'daily', 50000), ('Kos', 'monthly', 900000)],
          spent: {'Makan': 60000, 'Kos': 100000});
      await _open(t);
      expect(find.text('Lebih'), findsOneWidget);
      expect(find.text('Rp 10.000'), findsOneWidget);
      expect(find.text('Sisa'), findsOneWidget);
      expect(find.text('Rp 800.000'), findsOneWidget);
      final context = t.element(find.text('Rp 10.000'));
      expect(t.widget<Text>(find.text('Rp 10.000')).style!.color, AppTheme.expense(context));
      expect(t.widget<Text>(find.text('Rp 800.000')).style!.color, AppTheme.textPrimary(context));
    });

    _test('perkiraan memakai kuota bulan berjalan walau tanggal lain di bulan ini dibuka', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Makan', 'daily', 50000)]);
      final c = await _open(t);
      c.read(selectedDateForBudgetsProvider.notifier).state = _first;
      await _settle(t);
      final daysLeft = DateTime(_now.year, _now.month + 1, 0).day - _now.day + 1;
      expect(find.textContaining('(${CurrencyFormatter.format(50000 * daysLeft)})'), findsOneWidget);
      expect(find.text(CurrencyFormatter.format(5000000 - 50000 * daysLeft)), findsOneWidget);
    });

    _test('perkiraan yang belum siap tampil sebagai sedang dihitung, bukan Rp 0', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Makan', 'daily', 50000)]);
      final never = Completer<BudgetMonthSummary>();
      await _open(t, overrides: [
        currentMonthBudgetSummaryProvider.overrideWith((ref) => never.future),
      ]);
      expect(find.text('Menghitung…'), findsOneWidget);
    });

    _test('nonaktifkan dan hapus menjelaskan nasib transaksi, sesuai yang terjadi', (t) async {
      _phone(t, const Size(392, 1200));
      await _seed(t, [('Makan', 'daily', 50000)], spent: {'Makan': 20000});
      await _open(t);
      await _tap(t, find.text('Makan'));
      await _tap(t, find.text('Nonaktifkan Kuota'));
      expect(find.textContaining('tetap memakai kuota ini'), findsOneWidget);
      await _tap(t, find.text('Nonaktifkan'));
      expect((await _rows(t, 'daily_budgets')).single['is_active'], 0);
      expect((await _rows(t, 'transactions')).single['budget_id'], 'Makan');

      await _tap(t, find.text('Nonaktif'));
      await _tap(t, find.text('Makan'));
      await _tap(t, find.text('Hapus Kuota'));
      expect(find.textContaining('menjadi tanpa kuota'), findsOneWidget);
      await _tap(t, find.text('Hapus'));
      expect(await _rows(t, 'daily_budgets'), isEmpty);
      final tx = (await _rows(t, 'transactions')).single;
      expect([tx['amount'], tx['budget_id']], [20000, null]);
    });

    for (final (size, scale) in [
      (const Size(392, 873), 1.0),
      (const Size(360, 640), 1.0),
      (const Size(360, 640), 1.5),
    ]) {
      _test('nama panjang & nominal besar muat di ${size.width.toInt()} dp skala $scale', (t) async {
        _phone(t, size, scale);
        const long = 'Belanja Bulanan Keluarga Besar Termasuk Sabun dan Popok Bayi';
        await _seed(t, [(long, 'monthly', 999999999999), ('Makan', 'daily', 999999999999)],
            spent: {'Makan': CurrencyFormatter.maxAmount * 2, long: 950000000000});
        await _open(t);
        final list = find.byType(CustomScrollView);
        await t.drag(list, const Offset(0, -2000));
        await _settle(t);
        await _tap(t, find.text(long).first);
        await _tap(t, find.text('Edit Kuota'));
        await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -800));
        await _settle(t);
        expect(t.takeException(), isNull);
      });
    }
  });
}
