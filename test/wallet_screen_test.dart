// Layar & form Dompet dengan SQLite sungguhan (sqflite ffi).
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
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/wallets/presentation/wallets_screen.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_form_sheet.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_hero_card.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

import 'support/pump_until_done.dart';

late Directory _tmp;

Future<void> _settle(WidgetTester t, [int rounds = 14]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<T> _db<T>(WidgetTester t, Future<T> Function(Database db) f) =>
    pumpUntilDone(t, () async => f(await DatabaseHelper.instance.database));

/// Mengganti dompet bawaan. Id dompet = namanya.
Future<void> _seed(
  WidgetTester t,
  Map<String, int> wallets, {
  Set<String> archived = const {},
}) =>
    _db(t, (db) async {
      final iso = DateTime(2026).toIso8601String();
      await db.delete('wallets');
      for (final MapEntry(key: name, value: balance) in wallets.entries) {
        await db.insert('wallets', {
          'id': name, 'name': name, 'type': 'bank', 'opening_balance': balance,
          'is_archived': archived.contains(name) ? 1 : 0, 'created_at': iso, 'updated_at': iso,
        });
      }
    });

Map<String, Object?> _tx(String id, String type, int amount, {String? wallet, String? from, String? to}) {
  final now = DateTime.now();
  return {
    'id': id, 'type': type, 'amount': amount, 'wallet_id': wallet, 'source_wallet_id': from,
    'destination_wallet_id': to, 'occurred_at': now.toIso8601String(),
    'local_date': DateFormatter.toLocalDate(now), 'created_at': now.toIso8601String(),
    'updated_at': now.toIso8601String(),
  };
}

Future<ProviderContainer> _open(
  WidgetTester t, {
  Size size = const Size(392, 873),
  double scale = 1,
  List<Override> overrides = const [],
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(theme: AppTheme.darkTheme, home: const WalletsScreen()),
  ));
  await _settle(t);
  return ProviderScope.containerOf(t.element(find.byType(WalletsScreen)));
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

Future<void> _openForm(WidgetTester t, String wallet) async {
  await _tap(t, find.text(wallet));
  await _tap(t, find.text('Edit Dompet'));
}

Finder _inForm(Finder f) => find.descendant(of: find.byType(WalletFormSheet), matching: f);
Finder _inHero(Finder f) => find.descendant(of: find.byType(WalletHeroCard), matching: f);

String _dialogText(WidgetTester t) => t
    .widgetList<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)))
    .map((w) => w.data ?? '')
    .join(' ');

void _test(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      try {
        await body(t);
      } finally {
        await t.pumpWidget(const SizedBox());
        await _settle(t, 4);
        await pumpUntilDone(t, () => DatabaseHelper.instance.closeDatabase());
        await t.pump(const Duration(seconds: 11));
      }
    });

class _BrokenOnce extends WalletRepository {
  bool broken = true;

  @override
  Future<List<WalletModel>> getAll({bool includeArchived = false}) async =>
      broken ? throw StateError('rusak') : super.getAll(includeArchived: includeArchived);
}

class _NeverLoads extends WalletRepository {
  @override
  Future<List<WalletModel>> getAll({bool includeArchived = false}) => Completer<List<WalletModel>>().future;
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_wallet_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Form', () {
    _test('saldo minus tampil apa adanya, bisa diubah, dan koreksinya disebut lebih dulu', (t) async {
      await _seed(t, {'BCA': -50000});
      await _open(t);
      expect(find.text('Minus'), findsOneWidget);
      await _openForm(t, 'BCA');
      expect(_inForm(find.text('-Rp 50.000')), findsOneWidget);
      expect(_inForm(find.textContaining('Koreksi Saldo')), findsNothing);

      await t.enterText(find.byType(TextFormField).last, '-80000');
      await _settle(t, 3);
      expect(_inForm(find.textContaining('Saldo turun Rp 30.000')), findsOneWidget);
      expect(_inForm(find.textContaining('dicatat hari ini sebagai "Koreksi Saldo"')), findsOneWidget);
      await _tap(t, find.text('Simpan Perubahan'));

      expect(find.byType(WalletFormSheet), findsNothing);
      final tx = (await _db(t, (db) => db.query('transactions'))).single;
      expect([tx['type'], tx['amount'], tx['note']], ['expense', 30000, 'Koreksi Saldo']);
    });

    _test('mengembalikan saldo ke angka semula tidak membuat koreksi', (t) async {
      await _seed(t, {'BCA': 100000});
      await _open(t);
      await _openForm(t, 'BCA');
      await t.enterText(find.byType(TextFormField).last, '150000');
      await _settle(t, 3);
      expect(_inForm(find.textContaining('Saldo naik Rp 50.000')), findsOneWidget);
      await t.enterText(find.byType(TextFormField).last, '100000');
      await _settle(t, 3);
      expect(_inForm(find.textContaining('Koreksi Saldo')), findsNothing);
      await _tap(t, find.text('Simpan Perubahan'));
      expect(await _db(t, (db) => db.query('transactions')), isEmpty);
    });

    _test('sinkron saat form terbuka: kolom yang belum disentuh ikut, yang diubah dihitung ulang', (t) async {
      await _seed(t, {'BCA': 100000});
      final c = await _open(t);
      await _openForm(t, 'BCA');
      await _db(t, (db) => db.insert('transactions', _tx('a', 'expense', 30000, wallet: 'BCA')));
      c.invalidate(walletsProvider);
      await _settle(t);
      expect(_inForm(find.text('Rp 70.000')), findsOneWidget);

      await t.enterText(find.byType(TextFormField).last, '90000');
      await _db(t, (db) => db.insert('transactions', _tx('b', 'expense', 10000, wallet: 'BCA')));
      c.invalidate(walletsProvider);
      await _settle(t);
      expect(_inForm(find.text('Rp 90.000')), findsOneWidget);
      expect(_inForm(find.textContaining('Saldo naik Rp 30.000')), findsOneWidget);
    });

    _test('dompet yang sudah dihapus di HP lain: alasannya tampil di dalam form', (t) async {
      await _seed(t, {'BCA': 100000});
      await _open(t);
      await _openForm(t, 'BCA');
      await _db(t, (db) => db.delete('wallets'));
      await _tap(t, find.text('Simpan Perubahan'));
      expect(_inForm(find.text('Dompet ini sudah dihapus di HP lain.')), findsOneWidget);
    });
  });

  group('Layar', () {
    _test('arsip: saldo keluar dari total setelah diberi tahu, lalu bisa dipulihkan', (t) async {
      await _seed(t, {'BCA': 100000, 'GoPay': 25000});
      await _open(t);
      expect(_inHero(find.text('Rp 125.000')), findsOneWidget);
      await _tap(t, find.text('GoPay'));
      await _tap(t, find.text('Arsipkan Dompet'));
      expect(_dialogText(t), contains('Rp 25.000, tidak lagi dihitung di total saldo'));
      await _tap(t, find.widgetWithText(ElevatedButton, 'Arsipkan'));
      expect(_inHero(find.text('Rp 100.000')), findsOneWidget);
      expect(find.text('GoPay'), findsNothing);

      await _tap(t, find.text('Diarsipkan'));
      await _tap(t, find.text('GoPay'));
      await _tap(t, find.text('Pulihkan Dompet'));
      expect(_inHero(find.text('Rp 125.000')), findsOneWidget);
      expect(find.text('Tidak ada dompet di arsip'), findsOneWidget);
    });

    _test('jumlah di konfirmasi sama dengan yang benar-benar terhapus', (t) async {
      await _seed(t, {'BCA': 100000, 'GoPay': 0});
      await _db(t, (db) async {
        await db.insert('transactions', _tx('a', 'expense', 1000, wallet: 'GoPay'));
        await db.insert('transactions', _tx('b', 'income', 2000, wallet: 'GoPay'));
        await db.insert('transactions', _tx('c', 'expense', 3000, wallet: 'BCA'));
        await db.insert('transactions', _tx('d', 'transfer', 4000, from: 'BCA', to: 'GoPay'));
        // Transfer dari dompet yang sudah dihapus: tidak ada saldo lain yang memerlukannya.
        await db.insert('transactions', _tx('e', 'transfer', 5000, to: 'GoPay'));
      });
      final repo = WalletRepository();
      expect(await pumpUntilDone(t, () => repo.countOwnTransactions('GoPay')), 3);
      await pumpUntilDone(t, () => repo.delete('GoPay'));
      final left = await _db(t, (db) => db.query('transactions', orderBy: 'id'));
      expect(left.map((r) => r['id']), ['c', 'd']);
      expect(await pumpUntilDone(t, () => repo.getWalletBalance('BCA')), 93000);
    });

    _test('gagal memuat: ada tombol muat ulang, bukan total Rp 0', (t) async {
      await _seed(t, {'BCA': 100000});
      final repo = _BrokenOnce();
      await _open(t, overrides: [walletRepositoryProvider.overrideWithValue(repo)]);
      expect(find.text('Dompet gagal dimuat'), findsOneWidget);
      expect(find.textContaining('Rp'), findsNothing);
      repo.broken = false;
      await _tap(t, find.text('Muat ulang'));
      expect(_inHero(find.text('Rp 100.000')), findsOneWidget);
    });

    _test('selama memuat tidak menampilkan total Rp 0', (t) async {
      await _open(t, overrides: [walletRepositoryProvider.overrideWithValue(_NeverLoads())]);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('Rp'), findsNothing);
    });

    _test('tanpa dompet: ajakan membuat dompet', (t) async {
      await _seed(t, {});
      await _open(t);
      await _tap(t, find.text('Tambah Dompet'));
      expect(find.text('Tambah Dompet Baru'), findsOneWidget);
    });

    for (final scale in [1.0, 1.2, 1.5, 2.0]) {
      _test('nama panjang & saldo raksasa muat di 360x640, skala $scale', (t) async {
        const long = 'Bank Bersama Keluarga Besar untuk Tabungan dan Dana Darurat';
        const old = 'Rekening Lama Kantor yang Sudah Tidak Pernah Dipakai';
        await _seed(
          t,
          {long: 999999999999, 'BCA': -999999999999, 'GoPay': 5, old: 999999999999},
          archived: {old},
        );
        await _open(t, size: const Size(360, 640), scale: scale);
        expect(t.takeException(), isNull, reason: 'layar');
        await _tap(t, find.text(long));
        expect(find.text('Hapus Dompet'), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'menu');
        await _tap(t, find.text('Edit Dompet'));
        await t.enterText(find.byType(TextFormField).last, '-999999999999');
        await _settle(t);
        expect(t.takeException(), isNull, reason: 'form');
        await _tap(t, find.byIcon(Icons.close_rounded));
        await t.drag(find.byType(CustomScrollView), const Offset(0, 1500));
        await _settle(t, 25);
        await _tap(t, find.text('Diarsipkan'));
        expect(find.text(old), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'arsip');
      });
    }
  });
}
