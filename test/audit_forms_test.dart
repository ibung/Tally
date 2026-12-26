// Audit area "forms": form sheet, dialog detail, layar Dompet/Kuota, navigasi.
// Semua tes memakai SQLite sungguhan (sqflite ffi) dan widget asli.
//
// Penamaan: "BUG ..." = gagal hari ini karena cacat yang dilaporkan.
//           "OK ..."  = dugaan yang sudah diperiksa dan ternyata aman.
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
import 'package:tally/features/budgets/presentation/budgets_screen.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/budgets/presentation/widgets/budget_form_sheet.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_form_sheet.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/wallets/presentation/wallets_screen.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_form_sheet.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/shared/repositories/category_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';
import 'package:tally/shared/widgets/transaction_detail_dialog.dart';

late Directory _tmp;

String _d(DateTime d) => DateFormatter.toLocalDate(d);

/// Beri waktu DB (tanpa isolate, jadi cukup beberapa putaran event) + animasi untuk selesai.
Future<void> settle(WidgetTester t, [int rounds = 4]) async {
  for (var i = 0; i < rounds * 3; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(const Duration(milliseconds: 60));
  }
}

class SlowWalletRepo extends WalletRepository {
  @override
  Future<int> insert(WalletModel wallet) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return super.insert(wallet);
  }
}

/// Aplikasi dibuka kemarin: tanggalnya baru benar setelah refresh().
class _OpenedYesterday extends TodayNotifier {
  @override
  DateTime build() {
    final today = super.build();
    return DateTime(today.year, today.month, today.day - 1);
  }
}

/// Repo transaksi asli dengan jeda tulis, untuk menguji balapan saat menyimpan.
class SlowTxRepo extends TransactionRepository {
  @override
  Future<int> insert(TransactionModel transaction) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return super.insert(transaction);
  }
}

void auditTest(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    try {
      await body(t);
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await real(t, () => DatabaseHelper.instance.closeDatabase());
      await t.pump(const Duration(seconds: 11));
    }
  });
}

/// Menjalankan [f] di zona asli sambil terus memompa: operasi database milik aplikasi yang
/// masih berjalan di zona palsu memegang kunci database, jadi harus ikut diselesaikan.
Future<T> real<T>(WidgetTester t, Future<T> Function() f) async {
  Future<T>? result;
  var done = false;
  await t.runAsync(() async {
    result = f().whenComplete(() => done = true);
    result!.ignore();
  });
  for (var i = 0; !done && i < 200; i++) {
    await settle(t, 1);
  }
  if (!done) fail('operasi database tidak selesai');
  late T out;
  await t.runAsync(() async => out = await result!);
  return out;
}

Future<T> db<T>(WidgetTester t, Future<T> Function(Database db) f) =>
    real(t, () async => f(await DatabaseHelper.instance.database));

const _ts = '2026-01-01T08:00:00.000';

/// Buang seed bawaan lalu isi data minimal yang deterministik.
Future<void> seed(
  WidgetTester t, {
  Map<String, int> wallets = const {'Tunai': 100000},
  List<String> archivedWallets = const [],
  List<(String id, String type)> categories = const [('Makan', 'expense'), ('Gaji', 'income')],
  List<(String id, String period, int limit, String start, bool active)> budgets = const [],
  List<Map<String, Object?>> txs = const [],
}) {
  return db(t, (db) async {
    await db.delete('transactions');
    await db.delete('wallets');
    await db.delete('categories');
    await db.delete('daily_budgets');
    for (final e in wallets.entries) {
      await db.insert('wallets', {
        'id': e.key,
        'name': e.key,
        'type': 'cash',
        'opening_balance': e.value,
        'is_archived': archivedWallets.contains(e.key) ? 1 : 0,
        'created_at': _ts,
        'updated_at': _ts,
      });
    }
    for (final c in categories) {
      await db.insert('categories', {
        'id': c.$1,
        'name': c.$1,
        'type': c.$2,
        'icon': 'other',
        'is_archived': 0,
        'created_at': _ts,
        'updated_at': _ts,
      });
    }
    for (final b in budgets) {
      await db.insert('daily_budgets', {
        'id': b.$1,
        'name': b.$1,
        'period': b.$2,
        'daily_limit': b.$3,
        'start_date': b.$4,
        'end_date': null,
        'is_active': b.$5 ? 1 : 0,
        'created_at': _ts,
        'updated_at': _ts,
      });
    }
    for (final x in txs) {
      await db.insert('transactions', x);
    }
  });
}

Map<String, Object?> txRow(
  String id, {
  String type = 'expense',
  int amount = 20000,
  String? wallet = 'Tunai',
  String? src,
  String? dst,
  String? category = 'Makan',
  String? budget,
  String? note,
  DateTime? at,
}) {
  final w = at ?? DateTime.now();
  return {
    'id': id,
    'type': type,
    'amount': amount,
    'wallet_id': type == 'transfer' ? null : wallet,
    'source_wallet_id': src,
    'destination_wallet_id': dst,
    'category_id': type == 'transfer' ? null : category,
    'budget_id': budget,
    'occurred_at': w.toIso8601String(),
    'local_date': _d(w),
    'note': note,
    'created_at': w.toUtc().toIso8601String(),
    'updated_at': w.toUtc().toIso8601String(),
  };
}

Future<Map<String, Object?>> txById(WidgetTester t, String id) =>
    db(t, (db) async => (await db.query('transactions', where: 'id = ?', whereArgs: [id])).single);

Future<List<Map<String, Object?>>> allTx(WidgetTester t) =>
    db(t, (db) => db.query('transactions', orderBy: 'created_at'));

Future<int> balance(WidgetTester t, String wallet) async {
  return real(t, () => WalletRepository().getWalletBalance(wallet));
}

void phone(WidgetTester t, {Size size = const Size(360, 640), double scale = 1, double navBar = 0}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.view.padding = FakeViewPadding(top: 24, bottom: navBar);
  t.view.viewPadding = FakeViewPadding(top: 24, bottom: navBar);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
}

/// Aplikasi utuh (router, tab, provider asli).
Future<void> launchApp(WidgetTester t, {List<Override> overrides = const []}) async {
  await t.pumpWidget(ProviderScope(overrides: overrides, child: const TallyApp()));
  await t.pump(const Duration(milliseconds: 1100));
  await settle(t, 5);
}

/// Host kecil: satu tombol yang membuka sheet/dialog yang diuji.
Future<ProviderContainer> host(
  WidgetTester t,
  void Function(BuildContext ctx) open, {
  bool dark = false,
  List<Override> overrides = const [],
}) async {
  late BuildContext c;
  await t.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: Consumer(builder: (ctx, ref, _) {
          c = ctx;
          // Jaga provider tetap hidup seperti di Beranda.
          ref.watch(walletsProvider);
          ref.watch(budgetsProvider);
          ref.watch(categoriesProvider);
          ref.watch(transactionsProvider);
          return Center(
            child: TextButton(onPressed: () => open(ctx), child: const Text('BUKA')),
          );
        }),
      ),
    ),
  ));
  await settle(t);
  await t.tap(find.text('BUKA'));
  await settle(t);
  return ProviderScope.containerOf(c);
}

Future<TransactionModel> loadTx(WidgetTester t, String id) async {
  late TransactionModel tx;
  await t.runAsync(() async => tx = (await TransactionRepository().getById(id))!);
  return tx;
}

/// Gulir sampai [f] terlihat; tunggu dulu animasi "tampilkan kursor" setelah mengetik.
Future<void> reveal(WidgetTester t, Finder f) async {
  await settle(t, 2);
  await t.ensureVisible(f);
  await t.pump();
}

Future<void> tapButton(WidgetTester t, String label) async {
  final b = find.widgetWithText(ElevatedButton, label);
  await reveal(t, b);
  await t.tap(b);
  await settle(t);
}

Future<void> choose(WidgetTester t, String dropdownText, String item) async {
  // Hint dropdown dibungkus IgnorePointer, jadi ketuk titik tengahnya saja.
  final f = find.textContaining(dropdownText).first;
  await reveal(t, f);
  await t.tap(f, warnIfMissed: false);
  await settle(t, 3);
  await t.tap(find.textContaining(item).hitTestable().last);
  await settle(t, 3);
}

/// Kumpulkan semua error render (overflow dll) selama [f].
Future<List<String>> collectErrors(WidgetTester t, Future<void> Function() f) async {
  final errs = <String>[];
  final old = FlutterError.onError;
  FlutterError.onError = (d) {
    final at = RegExp(r'(\w+\.dart):(\d+)').allMatches(d.toDiagnosticsNode().toStringDeep())
        .map((m) => m.group(0)!)
        .where((l) => !l.startsWith('framework') && !l.startsWith('assertions'))
        .firstOrNull;
    errs.add('${d.exceptionAsString().split('\n').first} @$at');
  };
  try {
    await f();
  } finally {
    FlutterError.onError = old;
  }
  return errs;
}

Finder field(int i) => find.byType(TextFormField).at(i);

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await initializeDateFormatting('id_ID', null);
    // Font asli Android (Roboto) agar ukuran teks realistis, bukan font uji Ahem.
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
        File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
    final loader = FontLoader('Roboto');
    for (final w in ['regular', 'medium', 'bold', 'black']) {
      for (final p in ['Roboto-${w[0].toUpperCase()}${w.substring(1)}', 'roboto-$w']) {
        final f = File('$flutterRoot/bin/cache/artifacts/material_fonts/$p.ttf');
        if (f.existsSync()) {
          loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
          break;
        }
      }
    }
    await loader.load();
  });

  testWidgets('OK 0: font Roboto asli terpakai (ukuran teks realistis)', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: Column(children: [Text('iiiiii'), Text('MMMMMM')]))));
    expect(t.getSize(find.text('iiiiii')).width, lessThan(t.getSize(find.text('MMMMMM')).width / 2));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_forms_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  // ───────────────────────── DOMPET ─────────────────────────
  group('Form dompet', () {
    auditTest('BUG W1: ganti nama dompet bersaldo negatif tidak boleh membuat Koreksi Saldo', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 0}, txs: [txRow('a', amount: 50000)]);
      final wallet = await loadWallet(t, 'Tunai');
      expect(wallet.currentBalance, -50000);
      await host(t, (c) => WalletFormSheet.show(c, wallet: wallet));
      await t.enterText(field(0), 'Dompet Saku');
      await tapButton(t, 'Simpan Perubahan');
      final rows = await allTx(t);
      expect(rows.where((r) => r['note'] == 'Koreksi Saldo'), isEmpty,
          reason: 'hanya ganti nama, tapi tercatat koreksi');
      expect(await balance(t, 'Tunai'), -50000);
    });

    auditTest('OK W1b: ganti nama dompet bersaldo nol / positif tidak membuat koreksi', (t) async {
      phone(t);
      await seed(t, wallets: {'Nol': 0, 'Isi': 75000});
      for (final id in ['Nol', 'Isi']) {
        final wallet = await loadWallet(t, id);
        await host(t, (c) => WalletFormSheet.show(c, wallet: wallet));
        await t.enterText(field(0), '$id baru');
        await tapButton(t, 'Simpan Perubahan');
        expect((await loadWallet(t, id)).name, '$id baru');
        await t.pumpWidget(const SizedBox());
      }
      expect(await allTx(t), isEmpty);
    });

    auditTest('BUG W2: saldo berubah saat form terbuka, simpan nama saja tidak boleh mengoreksi balik', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 100000});
      final wallet = await loadWallet(t, 'Tunai');
      await host(t, (c) => WalletFormSheet.show(c, wallet: wallet));
      // mis. sinkronisasi Drive menggabungkan pengeluaran dari HP lain
      await db(t, (d) => d.insert('transactions', txRow('sync', amount: 30000)));
      await t.enterText(field(0), 'Dompet Saku');
      await tapButton(t, 'Simpan Perubahan');
      expect(await balance(t, 'Tunai'), 70000);
    });

    auditTest('BUG W3: konfirmasi hapus dompet harus menyebut transaksi & transfer ikut terhapus', (t) async {
      phone(t, size: const Size(411, 890));
      await seed(t, wallets: {'BCA': 1000000, 'GoPay': 0}, txs: [
        txRow('tf', type: 'transfer', amount: 400000, src: 'BCA', dst: 'GoPay'),
      ]);
      await launchApp(t);
      await tapTab(t, 'Dompet');
      expect(await balance(t, 'BCA'), 600000);
      await t.tap(find.text('GoPay'));
      await settle(t, 3);
      await t.tap(find.text('Hapus Dompet'));
      await settle(t, 3);
      final text = t
          .widgetList<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)))
          .map((w) => w.data ?? '')
          .join(' ');
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      // Akibat nyata: riwayat transfer hilang dan saldo BCA melompat lagi ke 1.000.000
      expect(await allTx(t), isEmpty);
      expect(await balance(t, 'BCA'), 1000000);
      expect(text.toLowerCase(), matches(RegExp(r'transaksi.*(ikut )?(ter|di)hapus')),
          reason: 'dialog hanya berkata: "$text"');
    });

    auditTest('BUG W4: setelah dompet dihapus, Beranda tidak boleh masih menampilkan transaksinya', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, wallets: {'BCA': 1000000, 'GoPay': 500000}, txs: [
        txRow('x', amount: 77000, wallet: 'GoPay', note: 'Makan siang'),
      ]);
      await launchApp(t);
      expect(find.textContaining('77.000'), findsWidgets);
      await tapTab(t, 'Riwayat');
      await tapTab(t, 'Dompet');
      await t.tap(find.text('GoPay'));
      await settle(t, 3);
      await t.tap(find.text('Hapus Dompet'));
      await settle(t, 3);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      expect(await allTx(t), isEmpty);
      await tapTab(t, 'Beranda');
      expect(find.textContaining('77.000'), findsNothing, reason: 'Beranda basi');
    });

    auditTest('BUG W5: setelah dompet dihapus, Riwayat tidak boleh masih menampilkan transaksinya', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, wallets: {'BCA': 1000000, 'GoPay': 500000}, txs: [
        txRow('x', amount: 77000, wallet: 'GoPay', note: 'Makan siang'),
      ]);
      await launchApp(t);
      await tapTab(t, 'Riwayat');
      expect(find.textContaining('77.000'), findsWidgets);
      await tapTab(t, 'Dompet');
      await t.tap(find.text('GoPay'));
      await settle(t, 3);
      await t.tap(find.text('Hapus Dompet'));
      await settle(t, 3);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      await tapTab(t, 'Riwayat');
      expect(find.textContaining('77.000'), findsNothing, reason: 'Riwayat basi');
    });

    auditTest('BUG W6: ganti nama dompet harus terlihat di Riwayat', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, wallets: {'GoPay': 500000}, txs: [txRow('x', amount: 77000, wallet: 'GoPay')]);
      await launchApp(t);
      await tapTab(t, 'Riwayat');
      expect(find.textContaining('GoPay'), findsWidgets);
      await tapTab(t, 'Dompet');
      await t.tap(find.text('GoPay'));
      await settle(t, 3);
      await t.tap(find.text('Edit Dompet'));
      await settle(t, 3);
      await t.enterText(field(0), 'OVO');
      await tapButton(t, 'Simpan Perubahan');
      await tapTab(t, 'Riwayat');
      expect(find.textContaining('GoPay'), findsNothing, reason: 'nama lama masih tampil');
    });
  });

  group('Dompet: lain-lain', () {
    auditTest('BUG W7: mengarsipkan dompet tidak boleh mengubah Pengeluaran hari ini di Beranda setelah aplikasi dibuka ulang', (t) async {
      phone(t);
      await seed(t, wallets: {'GoPay': 500000, 'Tunai': 0}, txs: [txRow('x', amount: 77000, wallet: 'GoPay')]);
      final c = await host(t, (c) {});
      Future<int> expense() async {
        final sub = c.listen(dailySummaryProvider, (_, __) {});
        await settle(t);
        final v = sub.read().value!.expense;
        sub.close();
        return v;
      }

      final before = await expense();
      await t.runAsync(() => c.read(walletsProvider.notifier).toggleArchive('GoPay', true));
      await settle(t);
      final after = await expense();
      c.invalidate(dailySummaryProvider); // sama dengan membuka ulang aplikasi
      final reopened = await expense();
      expect([before, after, reopened], [77000, 77000, 77000]);
    });

    auditTest('BUG W8: ketuk "Buat Dompet" dua kali beruntun tidak boleh membuat 2 dompet', (t) async {
      phone(t);
      await seed(t, wallets: {});
      await host(t, (c) => WalletFormSheet.show(c), overrides: [walletRepositoryProvider.overrideWithValue(SlowWalletRepo())]);
      await t.enterText(field(0), 'BCA');
      await t.enterText(field(1), '1000000');
      final b = find.widgetWithText(ElevatedButton, 'Buat Dompet');
      await reveal(t, b);
      await t.tap(b);
      await t.tap(b, warnIfMissed: false);
      await settle(t);
      expect((await db(t, (d) => d.query('wallets'))).length, 1);
    });
  });

  // ───────────────────────── TRANSAKSI: SIMPAN ─────────────────────────
  group('Form transaksi: simpan & edit', () {
    auditTest('BUG T1: Edit lalu pilih "Tanpa Kuota" harus melepas kuota', (t) async {
      phone(t);
      await seed(t,
          budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)],
          txs: [txRow('x', budget: 'Kuota Makan')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await choose(t, 'Kuota Makan', 'Tanpa Kuota');
      await tapButton(t, 'Simpan Perubahan');
      expect(find.byType(TransactionFormSheet), findsNothing, reason: 'form menutup seolah berhasil');
      expect((await txById(t, 'x'))['budget_id'], isNull);
    });

    auditTest('BUG T2: Edit lalu kosongkan catatan harus menghapus catatan', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x', note: 'salah tulis')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.ensureVisible(find.text('salah tulis'));
      await t.enterText(find.widgetWithText(TextFormField, 'salah tulis'), '');
      await tapButton(t, 'Simpan Perubahan');
      expect(find.byType(TransactionFormSheet), findsNothing, reason: 'tersimpan');
      expect((await txById(t, 'x'))['note'], isNull);
    });

    auditTest('BUG T3: Pengeluaran diubah jadi Transfer tidak boleh ikut terhapus saat dompet lamanya dihapus', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 500000, 'GoPay': 0, 'Tunai': 100000}, txs: [
        txRow('x', amount: 50000, wallet: 'Tunai', budget: null),
      ]);
      final tx = await loadTx(t, 'x');
      final c = await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.tap(find.text('Transfer'));
      await settle(t, 3);
      // Saat mengedit tidak ada dompet yang dipilihkan: asalnya tetap Tunai, tujuannya kosong.
      await choose(t, 'Tunai', 'BCA');
      await choose(t, 'Pilih dompet tujuan', 'GoPay');
      await tapButton(t, 'Simpan Perubahan');
      final row = await txById(t, 'x');
      expect([row['type'], row['source_wallet_id'], row['destination_wallet_id']], ['transfer', 'BCA', 'GoPay']);
      expect(await balance(t, 'GoPay'), 50000);
      await t.runAsync(() => c.read(walletsProvider.notifier).deleteWallet('Tunai'));
      expect(await balance(t, 'GoPay'), 50000, reason: 'transfer BCA->GoPay ikut lenyap');
    });

    auditTest('BUG T4: Pengeluaran berkuota/berkategori diubah jadi Transfer: kategori & kuota harus kosong', (t) async {
      phone(t);
      await seed(t,
          wallets: {'BCA': 500000, 'GoPay': 0},
          budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)],
          txs: [txRow('x', amount: 50000, wallet: 'BCA', budget: 'Kuota Makan')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.tap(find.text('Transfer'));
      await settle(t, 3);
      await choose(t, 'Pilih dompet tujuan', 'GoPay');
      await tapButton(t, 'Simpan Perubahan');
      final row = await txById(t, 'x');
      expect({'category': row['category_id'], 'budget': row['budget_id'], 'wallet': row['wallet_id']},
          {'category': null, 'budget': null, 'wallet': null});
    });

    auditTest('BUG T5: ketuk Simpan dua kali beruntun hanya boleh mencatat 1 transaksi', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c), overrides: [transactionRepositoryProvider.overrideWithValue(SlowTxRepo())]);
      await t.enterText(field(0), '15000');
      await choose(t, 'Pilih Kategori', 'Makan');
      final b = find.widgetWithText(ElevatedButton, 'Catat Transaksi');
      await reveal(t, b);
      await t.tap(b);
      await t.tap(b, warnIfMissed: false); // ketukan kedua sebelum frame berikutnya
      await settle(t);
      expect((await allTx(t)).length, 1);
    });

    auditTest('BUG T8: edit koreksi saldo (tanpa kategori) harus bisa disimpan', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x', type: 'income', category: null, note: 'Koreksi Saldo')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.enterText(field(0), '30000');
      await tapButton(t, 'Simpan Perubahan');
      expect(find.text('Kategori wajib dipilih'), findsNothing);
      expect((await txById(t, 'x'))['amount'], 30000);
    });

    auditTest('BUG T9: transaksi yang sudah terhapus (sinkron) tidak boleh "tersimpan" diam-diam', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await db(t, (d) => d.delete('transactions'));
      await t.enterText(field(0), '30000');
      await tapButton(t, 'Simpan Perubahan');
      expect(find.textContaining('sudah dihapus').hitTestable(), findsOneWidget,
          reason: 'form harus tetap terbuka dan menjelaskan bahwa tidak ada yang disimpan');
    });

    auditTest('BUG T11: mengetuk tab jenis yang sudah aktif tidak boleh menghapus kategori terpilih', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.tap(find.text('Pengeluaran'));
      await settle(t, 2);
      expect(find.text('Pilih Kategori'), findsNothing);
    });

    auditTest('BUG T12: pindah ke Transfer harus memakai dompet yang tadi dipilih sebagai sumber', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 500000, 'GoPay': 0, 'Tunai': 100000});
      await host(t, (c) => TransactionFormSheet.show(c));
      await choose(t, 'BCA', 'Tunai');
      await settle(t);
      expect(find.text('Tunai').hitTestable(), findsOneWidget, reason: 'dompet terpilih = Tunai');
      await reveal(t, find.text('Transfer'));
      await t.tap(find.text('Transfer'));
      await settle(t, 3);
      expect(find.text('Dari Dompet (Sumber)'), findsOneWidget, reason: 'mode transfer aktif');
      final src = t.state<FormFieldState<String>>(find.byType(DropdownButtonFormField<String>).at(0));
      expect(src.value, 'Tunai');
    });

    auditTest('OK T10: edit tanpa mengubah apa pun mempertahankan jam, dompet, kategori, kuota', (t) async {
      phone(t);
      final at = DateTime(2026, 3, 9, 7, 41, 23);
      await seed(t,
          budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)],
          txs: [txRow('x', budget: 'Kuota Makan', note: 'n', at: at)]);
      final before = await txById(t, 'x');
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await tapButton(t, 'Simpan Perubahan');
      expect(find.byType(TransactionFormSheet), findsNothing, reason: 'tersimpan');
      final after = Map.of(await txById(t, 'x'))..remove('updated_at');
      expect(after, Map.of(before)..remove('updated_at'));
    });
  });

  // ───────────────────────── TRANSAKSI: CEK SALDO ─────────────────────────
  group('Form transaksi: cek saldo saat edit', () {
    auditTest('BUG S1: Transfer salah catat, diubah jadi Pengeluaran dari dompet yang sama harus lolos', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 100000, 'GoPay': 0}, txs: [
        txRow('x', type: 'transfer', amount: 100000, src: 'BCA', dst: 'GoPay'),
      ]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.tap(find.text('Pengeluaran'));
      await settle(t, 3);
      expect(find.textContaining('Saldo BCA tidak mencukupi'), findsNothing,
          reason: 'BCA punya 100.000 sebelum transfer ini, jadi 100.000 seharusnya cukup');
    });

    auditTest('BUG S2: menukar arah transfer tidak boleh membuat dompet minus tanpa peringatan', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 100000, 'GoPay': 0}, txs: [
        txRow('x', type: 'transfer', amount: 100000, src: 'BCA', dst: 'GoPay'),
      ]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await choose(t, 'BCA', 'GoPay');
      await choose(t, 'GoPay', 'GoPay'); // buka-tutup agar stabil
      // tujuan -> BCA
      final dropdowns = find.byType(DropdownButtonFormField<String>);
      await t.ensureVisible(dropdowns.at(1));
      await t.pump();
      await t.tap(dropdowns.at(1));
      await settle(t, 3);
      await t.tap(find.text('BCA').hitTestable().last);
      await settle(t, 3);
      await tapButton(t, 'Simpan Perubahan');
      expect(await balance(t, 'GoPay'), greaterThanOrEqualTo(0),
          reason: 'GoPay awalnya 0, sekarang mengirim 100.000 ke BCA');
    });

    auditTest('BUG S3: Pemasukan diubah jadi Pengeluaran: cek saldo harus mengurangi pemasukan lama', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 0}, txs: [
        txRow('x', type: 'income', amount: 100000, category: 'Gaji'),
      ]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.tap(find.text('Pengeluaran'));
      await settle(t, 3);
      await choose(t, 'Pilih Kategori', 'Makan');
      await tapButton(t, 'Simpan Perubahan');
      expect(await balance(t, 'Tunai'), greaterThanOrEqualTo(0));
    });

    auditTest('OK S4: naikkan nominal pengeluaran lama menghitung balik nominal lama', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 100000}, txs: [txRow('x', amount: 90000)]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await t.enterText(field(0), '100000');
      await tapButton(t, 'Simpan Perubahan');
      expect(await balance(t, 'Tunai'), 0);
    });

    auditTest('BUG S5: pesan gagal saat Edit dari dialog detail harus terlihat (tidak tertutup sheet)', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 100000}, txs: [txRow('x', amount: 20000)]);
      await launchApp(t);
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Edit'));
      await settle(t);
      await t.enterText(field(0), '900000');
      await tapButton(t, 'Simpan Perubahan');
      expect(find.byType(TransactionFormSheet), findsOneWidget);
      // Satu di bawah nominal, satu di atas tombol simpan
      expect(find.textContaining('Saldo Tunai tidak mencukupi').hitTestable(), findsWidgets);
      expect((await txById(t, 'x'))['amount'], 20000);
    });

    auditTest('S7: mengganti catatan tetap bisa walau dompetnya sudah minus', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 0}, txs: [txRow('x', amount: 20000, note: 'salah tulis')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      await reveal(t, find.text('salah tulis'));
      await t.enterText(find.widgetWithText(TextFormField, 'salah tulis'), 'benar');
      await tapButton(t, 'Simpan Perubahan');
      expect((await txById(t, 'x'))['note'], 'benar');
    });

    auditTest('OK S6: pesan gagal saat Catat dari Beranda terlihat', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 100000});
      await launchApp(t);
      await t.tap(find.text('Catat'));
      await settle(t);
      await choose(t, 'Pilih Kategori', 'Makan');
      await tapButton(t, 'Catat Transaksi');
      expect(find.text('Nominal transaksi harus lebih besar dari Rp 0').hitTestable(), findsOneWidget);
    });
  });

  // ───────────────────────── DROPDOWN: NILAI TIDAK ADA ─────────────────────────
  group('Form transaksi: item diarsipkan / dijeda / dihapus', () {
    Future<Object?> openEdit(WidgetTester t, String id) async {
      final tx = await loadTx(t, id);
      final errs = await collectErrors(t, () => host(t, (c) => TransactionFormSheet.show(c, transaction: tx)));
      return t.takeException() ?? (errs.isEmpty ? null : errs.first);
    }

    auditTest('BUG D1: Edit transaksi dengan kategori diarsipkan tidak boleh crash', (t) async {
      phone(t);
      await seed(t, categories: [('Makan', 'expense'), ('Jajan', 'expense')], txs: [txRow('x')]);
      await db(t, (d) => d.update('categories', {'is_archived': 1}, where: "id='Makan'"));
      expect(await openEdit(t, 'x'), isNull);
    });

    auditTest('BUG D2: Edit transaksi dengan dompet diarsipkan tidak boleh crash', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 100000, 'Tunai': 100000}, archivedWallets: ['Tunai'], txs: [txRow('x')]);
      expect(await openEdit(t, 'x'), isNull);
      expect(find.text('Tunai (arsip)'), findsOneWidget);
    });

    auditTest('BUG D3: Edit transaksi dengan kuota dinonaktifkan tidak boleh crash', (t) async {
      phone(t);
      await seed(t, budgets: [
        ('Kuota Makan', 'daily', 25000, '2026-01-01', false),
        ('Kuota Kos', 'monthly', 900000, '2026-01-01', true),
      ], txs: [
        txRow('x', budget: 'Kuota Makan')
      ]);
      expect(await openEdit(t, 'x'), isNull);
      expect(find.text('Kuota Makan (nonaktif)'), findsOneWidget);
    });

    auditTest('BUG D4: Edit transfer dengan dompet diarsipkan tidak boleh crash', (t) async {
      phone(t);
      await seed(t, wallets: {'BCA': 100000, 'GoPay': 0, 'Lama': 0}, archivedWallets: ['Lama'], txs: [
        txRow('x', type: 'transfer', src: 'BCA', dst: 'Lama'),
      ]);
      expect(await openEdit(t, 'x'), isNull);
    });

    auditTest('BUG D5: kategori ganti jenis (Pengeluaran -> Pemasukan) lalu Edit transaksinya tidak boleh crash', (t) async {
      phone(t);
      await seed(t, categories: [('Makan', 'expense'), ('Jajan', 'expense')], txs: [txRow('x')]);
      // Aplikasi kini menolak perubahan ini, tetapi data dari versi lama / HP lain bisa memilikinya.
      await db(t, (d) => d.update('categories', {'type': 'income'}, where: "id='Makan'"));
      expect(await openEdit(t, 'x'), isNull);
      expect(find.text('Makan'), findsOneWidget, reason: 'kategorinya tetap terpilih');
    });

    auditTest('BUG D6: kuota dihapus, lalu Edit transaksi dari Beranda tidak boleh crash / gagal simpan', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, budgets: [
        ('Kuota Makan', 'daily', 25000, '2026-01-01', true),
        ('Kuota Kos', 'monthly', 900000, '2026-01-01', true),
      ], txs: [
        txRow('x', budget: 'Kuota Makan')
      ]);
      await launchApp(t);
      await tapTab(t, 'Kuota');
      await t.tap(find.text('Kuota Makan'));
      await settle(t, 3);
      await t.tap(find.text('Hapus Kuota'));
      await settle(t, 3);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      expect((await txById(t, 'x'))['budget_id'], isNull, reason: 'FK ON DELETE SET NULL');
      await tapTab(t, 'Beranda');
      await openDetailFromHome(t, '20.000');
      final stale = find.text('Kuota Makan').evaluate().isNotEmpty;
      final errs = await collectErrors(t, () async {
        await t.tap(find.text('Edit'));
        await settle(t);
      });
      final ex = t.takeException();
      expect(ex == null && errs.isEmpty && !stale, isTrue, reason: 'stale=$stale ex=$ex errs=$errs');
    });

    auditTest('BUG D7: kuota terakhir dihapus, lalu simpan Edit dari Beranda tidak boleh gagal FOREIGN KEY', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)], txs: [
        txRow('x', budget: 'Kuota Makan')
      ]);
      await launchApp(t);
      await tapTab(t, 'Kuota');
      await t.tap(find.text('Kuota Makan'));
      await settle(t, 3);
      await t.tap(find.text('Hapus Kuota'));
      await settle(t, 3);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      await tapTab(t, 'Beranda');
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Edit'));
      await settle(t);
      await t.enterText(field(0), '30000');
      await tapButton(t, 'Simpan Perubahan');
      final msgs = t.widgetList<Text>(find.descendant(of: find.byType(SnackBar), matching: find.byType(Text))).map((w) => w.data).toList();
      expect((await txById(t, 'x'))['amount'], 30000, reason: 'pesan: $msgs');
    });

    auditTest('BUG D8: dompet terpilih diarsipkan lalu dihapus (sinkron) saat form terbuka tidak boleh crash', (t) async {
      phone(t, size: const Size(400, 900));
      await seed(t, wallets: {'BCA': 100000, 'GoPay': 0, 'Tunai': 100000});
      final c = await host(t, (c) => TransactionFormSheet.show(c));
      await choose(t, 'BCA', 'Tunai');
      final errs = await collectErrors(t, () async {
        await real(t, () => c.read(walletsProvider.notifier).toggleArchive('Tunai', true));
        await settle(t);
        expect(find.text('Tunai (arsip)').hitTestable(), findsOneWidget);
        await real(t, () => c.read(walletsProvider.notifier).deleteWallet('Tunai'));
        await settle(t);
      });
      expect(t.takeException(), isNull);
      expect(errs, isEmpty);
      expect(find.text('Pilih dompet').hitTestable(), findsOneWidget, reason: 'pilihan menjadi kosong, bukan dompet lain');
    });

    auditTest('BUG D10: kategori dihapus, lalu Edit transaksi dari Beranda tidak boleh crash', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, categories: [('Makan', 'expense'), ('Jajan', 'expense')], txs: [txRow('x')]);
      await launchApp(t);
      await t.runAsync(() async {
        final c = ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
        await c.read(categoriesProvider.notifier).deleteCategory('Makan');
      });
      await settle(t);
      await openDetailFromHome(t, '20.000');
      final errs = await collectErrors(t, () async {
        await t.tap(find.text('Edit'));
        await settle(t);
      });
      expect(errs, isEmpty);
    });

    auditTest('OK D9: satu-satunya kuota dinonaktifkan: edit transaksi mempertahankan kuotanya', (t) async {
      phone(t);
      await seed(t, budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', false)], txs: [txRow('x', budget: 'Kuota Makan')]);
      expect(await openEdit(t, 'x'), isNull);
      await tapButton(t, 'Simpan Perubahan');
      expect(find.byType(TransactionFormSheet), findsNothing, reason: 'tersimpan');
      expect((await txById(t, 'x'))['budget_id'], 'Kuota Makan');
    });
  });

  // ───────────────────────── TANGGAL & JAM ─────────────────────────
  group('Form transaksi: tanggal', () {
    auditTest('BUG C1: aplikasi dibuka 3 jam lalu, transaksi baru harus berjam sekarang', (t) async {
      phone(t);
      await seed(t);
      final opened = DateTime.now().subtract(const Duration(minutes: 3));
      await launchApp(t, overrides: [selectedTransactionDateProvider.overrideWith((ref) => opened)]);
      await recordExpense(t, '15000');
      final at = DateTime.parse((await allTx(t)).single['occurred_at'] as String);
      expect(DateTime.now().difference(at).inSeconds.abs(), lessThan(60),
          reason: 'jam transaksi = jam aplikasi dibuka ($at)');
    });

    auditTest('BUG C2: aplikasi masih di memori sejak kemarin, transaksi baru harus tercatat hari ini', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t, overrides: [todayProvider.overrideWith(_OpenedYesterday.new)]);
      // HP dibuka lagi esok harinya
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
          AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await settle(t);
      await recordExpense(t, '15000');
      expect((await allTx(t)).single['local_date'], _d(DateTime.now()));
    });

    auditTest('BUG C5: transaksi bertanggal besok tidak boleh mengubah saldo hari ini', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 100000});
      final c = await host(t, (c) => TransactionFormSheet.show(c, date: DateTime.now().add(const Duration(days: 1))));
      await t.tap(find.text('Pemasukan'));
      await settle(t, 2);
      await t.enterText(field(0), '5000000');
      await choose(t, 'Pilih Kategori', 'Gaji');
      await tapButton(t, 'Catat Transaksi');
      expect(c.read(totalActiveBalanceProvider), 100000);
    });

    auditTest('BUG C3: pilih tanggal lalu batal di pemilih jam tidak boleh membuang tanggalnya', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c, date: DateTime(2026, 12, 25)));
      await reveal(t, find.text('25 Des 2026'));
      await t.tap(find.text('25 Des 2026'));
      await settle(t, 3);
      await t.tap(find.text('10'));
      await t.pump();
      await t.tap(find.text('OK'));
      await settle(t, 3);
      // Tanggal dan jam kini dua tombol terpisah
      await reveal(t, find.byIcon(Icons.schedule_rounded));
      await t.tap(find.byIcon(Icons.schedule_rounded));
      await settle(t, 3);
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await settle(t, 3);
      expect(find.text('10 Des 2026'), findsOneWidget);
    });

    auditTest('C6: tanggal di luar 2020-2035 tetap bisa dibuka di pemilih tanggal', (t) async {
      phone(t);
      await seed(t);
      for (final (year, limit) in [(2019, 'January 2020'), (2036, 'December 2035')]) {
        await host(t, (c) => TransactionFormSheet.show(c, date: DateTime(year, 6, 15)));
        await reveal(t, find.text('15 Jun $year'));
        await t.tap(find.text('15 Jun $year'));
        await settle(t, 3);
        expect(t.takeException(), isNull);
        expect(find.text(limit), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      }
    });

    auditTest('BUG C4: pemilih tanggal harus berbahasa Indonesia', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t);
      await t.tap(find.text('Catat'));
      await settle(t);
      final row = find.byIcon(Icons.calendar_today_rounded).hitTestable();
      await t.ensureVisible(find.text('Tanggal & Waktu Transaksi'));
      await t.pump();
      await t.tap(row.evaluate().isEmpty ? find.byIcon(Icons.calendar_today_rounded).last : row.last);
      await settle(t, 3);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(find.text('Select date'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
    });
  });

  // ───────────────────────── NOMINAL ─────────────────────────
  group('Form transaksi: kolom nominal', () {
    Future<void> type(WidgetTester t, String text, int caret) async {
      t.testTextInput.updateEditingValue(
          TextEditingValue(text: text, selection: TextSelection.collapsed(offset: caret)));
      await t.pump();
    }

    String amount(WidgetTester t) => t.widget<TextFormField>(field(0)).controller!.text;

    auditTest('BUG N1: menyisipkan 2 angka di tengah nominal tidak boleh loncat ke akhir', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.showKeyboard(field(0));
      await t.enterText(field(0), '15000');
      await t.pump();
      expect(amount(t).replaceAll('\u00a0', ' '), 'Rp 15.000');
      // kursor setelah "1" -> ketik "2" lalu "3": yang dimaksud 1.235.000
      final ctl = t.widget<TextFormField>(field(0)).controller!;
      final before = ctl.text;
      final at = before.indexOf('1') + 1;
      ctl.selection = TextSelection.collapsed(offset: at);
      await t.pump();
      await type(t, '${before.substring(0, at)}2${before.substring(at)}', at + 1);
      final s1 = ctl.text, c1 = ctl.selection.baseOffset;
      await type(t, '${s1.substring(0, c1)}3${s1.substring(c1)}', c1 + 1);
      expect(CurrencyFormatter.parseInt(ctl.text), 1235000, reason: 'jadi ${ctl.text}, kursor setelah ketikan pertama di $c1/${s1.length}');
    });

    auditTest('BUG N2: tempel "Rp 50.000,00" tidak boleh menjadi 5.000.000', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.enterText(field(0), 'Rp 50.000,00');
      await t.pump();
      expect(CurrencyFormatter.parseInt(amount(t)), 50000);
    });

    auditTest('BUG N3: angka ke-20 tidak boleh mengosongkan kolom', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.enterText(field(0), '9' * 18);
      await t.pump();
      await t.enterText(field(0), '9' * 20);
      await t.pump();
      expect(amount(t), isNotEmpty);
    });

    auditTest('BUG N4: dua pemasukan raksasa tidak boleh membuat semua dompet gagal dimuat', (t) async {
      phone(t);
      await seed(t, wallets: {'Tunai': 0});
      final c = await host(t, (c) => TransactionFormSheet.show(c));
      for (var i = 0; i < 2; i++) {
        if (i > 0) {
          await t.tap(find.text('BUKA'));
          await settle(t);
        }
        await t.tap(find.text('Pemasukan'));
        await settle(t, 3);
        await t.enterText(field(0), '9${'0' * 18}');
        await choose(t, 'Pilih Kategori', 'Gaji');
        await tapButton(t, 'Catat Transaksi');
      }
      final w = c.read(walletsProvider);
      expect(w.hasError, isFalse, reason: '${w.error}');
    });

    auditTest('OK N5: nol di depan dibuang, nominal 0 ditolak', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.enterText(field(0), '00015000');
      await t.pump();
      expect(CurrencyFormatter.parseInt(amount(t)), 15000);
      await t.enterText(field(0), '000');
      await t.pump();
      expect(amount(t), '');
      await choose(t, 'Pilih Kategori', 'Makan');
      await tapButton(t, 'Catat Transaksi');
      expect(await allTx(t), isEmpty);
      expect(find.byType(TransactionFormSheet), findsOneWidget);
    });
  });

  // ───────────────────────── KUOTA ─────────────────────────
  group('Kuota', () {
    auditTest('BUG K1: buka Edit pengeluaran berkuota tanpa mengubah apa pun tidak boleh memperingatkan "melebihi"', (t) async {
      phone(t);
      await seed(t, budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)], txs: [txRow('x', budget: 'Kuota Makan')]);
      final tx = await loadTx(t, 'x');
      await host(t, (c) => TransactionFormSheet.show(c, transaction: tx));
      expect(find.textContaining('Nominal ini melebihi sisa kuota'), findsNothing,
          reason: '20.000 dari batas 25.000: tidak melebihi');
    });

    auditTest('BUG K2: tanggal transaksi lain hari, sisa kuota harus milik tanggal itu', (t) async {
      phone(t);
      await seed(t, budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)], txs: [txRow('x', amount: 25000, budget: 'Kuota Makan')]);
      // hari ini habis; mencatat untuk kemarin yang masih utuh 25.000
      await host(t, (c) => TransactionFormSheet.show(c, date: DateTime.now().subtract(const Duration(days: 1))));
      await t.enterText(field(0), '10000');
      await choose(t, 'Tanpa Kuota', 'Kuota Makan');
      expect(find.textContaining('Nominal ini melebihi sisa kuota'), findsNothing);
    });

    auditTest('BUG K3: ubah Harian -> Bulanan: tanggal mulai di form harus benar-benar tersimpan', (t) async {
      phone(t);
      final now = DateTime.now();
      final start = _d(DateTime(now.year, now.month - 1, 10));
      await seed(t, budgets: [('Kos', 'daily', 40000, start, true)]);
      final b = await loadBudget(t, 'Kos');
      await host(t, (c) => BudgetFormSheet.show(c, budget: b));
      await t.tap(find.text('Bulanan'));
      await settle(t, 3);
      final first = DateTime(now.year, now.month, 1);
      expect(find.textContaining('Dihitung dari tanggal 1 sampai akhir bulan'), findsOneWidget,
          reason: 'form menyebut tanggal 1');
      await tapButton(t, 'Simpan Perubahan');
      final row = await db(t, (d) => d.query('daily_budgets'));
      expect(row.single['period'], 'monthly');
      expect(row.single['start_date'], _d(first));
    });

    auditTest('BUG K4: kuota bulanan bekas harian harus bersiklus tanggal 1 s/d akhir bulan', (t) async {
      phone(t);
      final now = DateTime.now();
      final start = _d(DateTime(now.year, now.month - 1, 10));
      await seed(t, budgets: [('Kos', 'daily', 40000, start, true)], txs: [
        txRow('awal', amount: 30000, budget: 'Kos', at: DateTime(now.year, now.month, 1, 9)),
        txRow('tengah', amount: 5000, budget: 'Kos', at: DateTime(now.year, now.month, 10, 9)),
      ]);
      final b = await loadBudget(t, 'Kos');
      await host(t, (c) => BudgetFormSheet.show(c, budget: b));
      await t.tap(find.text('Bulanan'));
      await settle(t, 3);
      await tapButton(t, 'Simpan Perubahan');
      final after = await loadBudget(t, 'Kos');
      expect({'spent (kartu)': after.spent, 'cycle': after.startDate},
          {'spent (kartu)': after.monthSpent, 'cycle': _d(DateTime(now.year, now.month, 1))},
          reason: 'kartu kuota vs ringkasan bulan');
    });

    auditTest('OK K5: hanya ganti nama kuota harian yang sudah berjalan: tanggal mulai tetap', (t) async {
      phone(t);
      await seed(t, budgets: [('Makan', 'daily', 25000, '2026-02-10', false)]);
      final b = await loadBudget(t, 'Makan');
      await host(t, (c) => BudgetFormSheet.show(c, budget: b));
      await t.enterText(field(0), 'Makan Siang');
      await tapButton(t, 'Simpan Perubahan');
      final row = (await db(t, (d) => d.query('daily_budgets'))).single;
      expect([row['name'], row['start_date'], row['is_active'], row['end_date']], ['Makan Siang', '2026-02-10', 0, null]);
    });

    auditTest('BUG K6: nama kuota lama tidak boleh tampil di detail transaksi setelah kuota diganti nama', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)], txs: [txRow('x', budget: 'Kuota Makan')]);
      await launchApp(t);
      await tapTab(t, 'Kuota');
      await t.tap(find.text('Kuota Makan'));
      await settle(t, 3);
      await t.tap(find.text('Edit Kuota'));
      await settle(t, 3);
      await t.enterText(field(0), 'Jajan');
      await tapButton(t, 'Simpan Perubahan');
      await tapTab(t, 'Beranda');
      await openDetailFromHome(t, '20.000');
      expect(find.text('Kuota Makan'), findsNothing);
    });

    auditTest('BUG K8: "Sampai Tanggal" yang dipilih harus benar-benar membatasi kuota (atau tidak ditawarkan)', (t) async {
      phone(t);
      await seed(t, budgets: [('Kos', 'monthly', 900000, '2026-10-01', true)], txs: [
        txRow('x', amount: 70000, budget: 'Kos', at: DateTime(2026, 10, 25, 9)),
      ]);
      await db(t, (d) => d.update('daily_budgets', {'end_date': '2026-10-15'}));
      late DailyBudgetModel b;
      await t.runAsync(() async => b = (await BudgetRepository().getById('Kos', forLocalDate: '2026-10-25'))!);
      await host(t, (c) => BudgetFormSheet.show(c, budget: b));
      expect(find.text('Sampai Tanggal').evaluate().isEmpty || b.spent == 0, isTrue,
          reason: 'disimpan sampai 15 Okt, tetapi siklusnya tetap ${b.startDate}..${b.endDate} dan transaksi 25 Okt tetap dihitung (${b.spent})');
    });

    auditTest('OK K7: batas 0 ditolak', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => BudgetFormSheet.show(c));
      await t.enterText(field(0), 'X');
      await t.enterText(field(1), '0');
      await tapButton(t, 'Buat Kuota');
      expect(find.text('Batas kuota harus lebih besar dari 0'), findsOneWidget);
      expect(await db(t, (d) => d.query('daily_budgets')), isEmpty);
    });
  });

  // ───────────────────────── KATEGORI ─────────────────────────
  group('Kategori', () {
    auditTest('BUG G1: nama kategori kembar (jenis sama) harus ditolak', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => CategoryFormSheet.show(c));
      await t.enterText(field(0), 'makan ');
      await tapButton(t, 'Buat Kategori');
      final rows = await db(t, (d) => d.query('categories', where: "type='expense'"));
      expect(rows.length, 1, reason: '${rows.map((r) => r['name'])}');
    });

    auditTest('BUG G2: ganti nama kategori harus terlihat di Beranda & Riwayat', (t) async {
      phone(t, size: const Size(400, 1600));
      await seed(t, txs: [txRow('x')]);
      await launchApp(t);
      expect(find.text('Makan'), findsWidgets);
      await tapTab(t, 'Riwayat');
      await t.runAsync(() async {
        final c = ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
        await c.read(categoriesProvider.notifier).updateCategory(id: 'Makan', name: 'Kuliner', type: (await CategoryRepository().getById('Makan'))!.type);
      });
      await settle(t);
      final history = find.text('Makan').evaluate().isNotEmpty;
      await tapTab(t, 'Beranda');
      final home = find.text('Makan').evaluate().isNotEmpty;
      expect({'riwayat basi': history, 'beranda basi': home}, {'riwayat basi': false, 'beranda basi': false});
    });

    auditTest('OK G3: tambah kategori dari form transaksi tidak mengubah pilihan yang sudah ada', (t) async {
      phone(t);
      await seed(t);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.enterText(field(0), '5000');
      await choose(t, 'Pilih Kategori', 'Makan');
      await t.ensureVisible(find.text('+ Tambah Kategori'));
      await t.pump();
      await t.tap(find.text('+ Tambah Kategori'));
      await settle(t);
      await t.enterText(find.descendant(of: find.byType(CategoryFormSheet), matching: find.byType(TextFormField)), 'Jajan');
      await tapButton(t, 'Buat Kategori');
      expect(find.byType(CategoryFormSheet), findsNothing);
      await tapButton(t, 'Catat Transaksi');
      expect((await allTx(t)).single['category_id'], 'Makan');
    });

    auditTest('BUG G4: belum ada kategori: pesan di dalam form, tombol "Buat" aman, tidak ada sisa pesan setelah ditutup', (t) async {
      phone(t);
      await seed(t, categories: [('Gaji', 'income')]);
      await host(t, (c) => TransactionFormSheet.show(c));
      await t.enterText(field(0), '5000');
      await tapButton(t, 'Catat Transaksi');
      expect(find.text('Kategori wajib dipilih').hitTestable(), findsOneWidget);
      final errs = await collectErrors(t, () async {
        await tapButton(t, 'Buat');
        expect(find.byType(CategoryFormSheet), findsOneWidget);
        await t.binding.handlePopRoute();
        await settle(t);
        await t.binding.handlePopRoute();
        await settle(t);
      });
      expect(find.byType(TransactionFormSheet), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      final ex = t.takeException();
      expect(ex == null && errs.isEmpty, isTrue, reason: 'ex=$ex errs=$errs');
    });
  });

  // ───────────────────────── DIALOG DETAIL ─────────────────────────
  group('Dialog detail', () {
    auditTest('OK X1: Edit dari dialog membuka form; Hapus menghapus & Beranda diperbarui', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x')]);
      await launchApp(t);
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Edit'));
      await settle(t);
      expect(find.byType(TransactionFormSheet), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle(t);
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Hapus'));
      await settle(t, 3);
      await t.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(await allTx(t), isEmpty);
      expect(find.textContaining('20.000'), findsNothing);
    });

    auditTest('BUG X2: catatan panjang tidak boleh membuat tombol Hapus/Edit keluar layar (360x640)', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x', note: List.filled(18, 'Belanja bulanan di pasar bersama keluarga besar.').join(' '))]);
      final tx = await loadTx(t, 'x');
      final errs = await collectErrors(t, () => host(t, (c) => showTransactionDetailDialog(c, tx, Icons.abc)));
      expect(find.text('Edit').hitTestable(), findsOneWidget, reason: 'tombol Edit di luar layar; $errs');
    });

    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      auditTest('X3: dialog transfer + catatan pendek + nominal besar, skala $scale (360x640)', (t) async {
        phone(t, scale: scale);
        await seed(t, wallets: {'Rekening BCA Utama': 0, 'GoPay': 0}, txs: [
          txRow('x', type: 'transfer', amount: 125000000000, src: 'Rekening BCA Utama', dst: 'GoPay', note: 'Bayar kos bulan Desember'),
        ]);
        final tx = await loadTx(t, 'x');
        final errs = await collectErrors(t, () => host(t, (c) => showTransactionDetailDialog(c, tx, Icons.abc)));
        expect(errs, isEmpty);
      });
    }
  });

  // ───────────────────────── TATA LETAK ─────────────────────────
  group('Tata letak 360x640', () {
    for (final dark in [false, true]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        auditTest('L1: semua form muat, skala $scale ${dark ? 'gelap' : 'terang'}', (t) async {
          phone(t, scale: scale);
          await seed(t,
              wallets: {'Rekening BCA Utama': 125000000, 'Tunai': 100000},
              budgets: [('Kuota Makan', 'daily', 25000, '2026-01-01', true)],
              txs: [txRow('x', budget: 'Kuota Makan')]);
          final tx = await loadTx(t, 'x');
          final w = await loadWallet(t, 'Rekening BCA Utama');
          final result = <String, List<String>>{};
          Future<void> probe(String name, void Function(BuildContext) open) async {
            final errs = await collectErrors(t, () async {
              await host(t, open, dark: dark);
              if (find.byType(Scrollable).evaluate().isNotEmpty) {
                await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -600));
                await settle(t, 2);
              }
            });
            t.takeException();
            if (errs.isNotEmpty) result[name] = errs;
            await t.pumpWidget(const SizedBox());
            await settle(t, 2);
          }

          await probe('transaksi baru', (c) => TransactionFormSheet.show(c));
          await probe('transaksi edit', (c) => TransactionFormSheet.show(c, transaction: tx));
          await probe('dompet', (c) => WalletFormSheet.show(c, wallet: w));
          await probe('kuota', (c) => BudgetFormSheet.show(c));
          await probe('kategori', (c) => CategoryFormSheet.show(c));
          expect(result, isEmpty);
        });
      }
    }

    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      auditTest('L2: layar Dompet & Kuota + menu opsinya muat, skala $scale', (t) async {
        phone(t, scale: scale);
        await seed(t,
            wallets: {'Rekening BCA Utama': 125000000, 'Tunai': 1000000},
            budgets: [
              ('Belanja Bulanan Keluarga', 'monthly', 12500000, '2026-01-01', true),
              ('Kuota Makan', 'daily', 25000, '2026-01-01', true),
            ],
            txs: [txRow('x', amount: 90000, budget: 'Kuota Makan')]);
        final result = <String, List<String>>{};
        Future<void> probe(String name, Future<void> Function() f) async {
          final errs = await collectErrors(t, f);
          t.takeException();
          if (errs.isNotEmpty) result[name] = errs;
        }

        Future<void> screen(Widget s) async {
          await t.pumpWidget(ProviderScope(
              key: UniqueKey(),
              child: MaterialApp(theme: AppTheme.lightTheme, home: s)));
          await settle(t);
        }

        await probe('layar dompet', () => screen(const WalletsScreen()));
        await probe('opsi dompet', () async {
          await t.tap(find.text('Rekening BCA Utama'));
          await settle(t, 3);
        });
        await probe('layar kuota', () => screen(const BudgetsScreen()));
        await probe('opsi kuota', () async {
          await t.drag(find.byType(CustomScrollView), const Offset(0, -300));
          await settle(t, 2);
          await t.tap(find.text('Belanja Bulanan Keluarga').first);
          await settle(t, 3);
        });
        expect(result, isEmpty);
      });
    }

    auditTest('BUG L3: tombol simpan Edit tidak boleh tertutup bilah navigasi 3 tombol (48dp)', (t) async {
      phone(t, navBar: 48);
      await seed(t, txs: [txRow('x')]);
      await launchApp(t);
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Edit'));
      await settle(t);
      final b = find.widgetWithText(ElevatedButton, 'Simpan Perubahan');
      await t.ensureVisible(b);
      await t.pump();
      expect(t.getRect(b).bottom, lessThanOrEqualTo(640 - 48));
    });

    auditTest('L4: keyboard terbuka, kolom Catatan & tombol simpan tetap terjangkau', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t);
      await t.tap(find.text('Catat'));
      await settle(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await settle(t, 3);
      final errs = await collectErrors(t, () async {
        final note = find.byType(TextFormField).last;
        await t.ensureVisible(note);
        await t.pump();
        await t.tap(note);
        await settle(t, 3);
      });
      expect(errs, isEmpty);
      expect(t.getRect(find.byType(TextFormField).last).bottom, lessThanOrEqualTo(360));
      final b = find.widgetWithText(ElevatedButton, 'Catat Transaksi');
      await reveal(t, b);
      expect(t.getRect(b).bottom, lessThanOrEqualTo(360));
    });

    auditTest('L5: keyboard terbuka saat Edit (root navigator)', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x')]);
      await launchApp(t);
      await openDetailFromHome(t, '20.000');
      await t.tap(find.text('Edit'));
      await settle(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      final errs = await collectErrors(t, () => settle(t, 3));
      expect(errs, isEmpty);
      final b = find.widgetWithText(ElevatedButton, 'Simpan Perubahan');
      await t.ensureVisible(b);
      await t.pump();
      expect(t.getRect(b).bottom, lessThanOrEqualTo(360));
      expect(t.getRect(field(0)).top, isNotNull);
    });
  });

  // ───────────────────────── NAVIGASI ─────────────────────────
  group('Navigasi', () {
    auditTest('BUG V1: tombol kembali Android dari tab lain harus ke Beranda, bukan keluar aplikasi', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t);
      final exits = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') exits.add(call.method);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      for (final tab in ['Riwayat', 'Dompet', 'Kuota', 'Kategori']) {
        await tapTab(t, tab);
        await t.binding.handlePopRoute();
        await settle(t, 3);
      }
      expect(exits, isEmpty, reason: 'aplikasi tertutup ${exits.length}x');
    });

    auditTest('OK V4: tema berganti saat form terbuka tidak menghilangkan isian', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t);
      await t.tap(find.text('Catat'));
      await settle(t);
      await t.enterText(field(0), '15000');
      await settle(t, 2);
      ProviderScope.containerOf(t.element(find.byType(TransactionFormSheet)))
          .read(themeModeProvider.notifier)
          .toggle();
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.byType(TransactionFormSheet), findsOneWidget);
      expect(find.textContaining('15.000'), findsWidgets);
    });

    auditTest('OK V2: tombol kembali menutup sheet/dialog, bukan aplikasi', (t) async {
      phone(t);
      await seed(t, txs: [txRow('x')]);
      await launchApp(t);
      final exits = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') exits.add(call.method);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await t.tap(find.text('Catat'));
      await settle(t);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.byType(TransactionFormSheet), findsNothing);
      await openDetailFromHome(t, '20.000');
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Waktu Transaksi'), findsNothing);
      expect(exits, isEmpty);
    });

    auditTest('BUG V3: sheet form harus menutupi bilah tab & AppBar (tidak bisa pindah tab saat mengisi)', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t);
      await t.tap(find.text('Catat'));
      await settle(t);
      await t.tap(find.text('Kuota').hitTestable().last, warnIfMissed: false);
      await settle(t);
      expect(find.byType(BudgetsScreen).hitTestable(), findsNothing,
          reason: 'pindah tab, form tertinggal terbuka di Beranda');
    });
  });

  // Kedua tes ini merusak Navigator (itulah cacatnya) dan membocorkan state global
  // binding, jadi sengaja ditaruh paling akhir.
  group('Zz: balapan pop', () {
    auditTest('BUG T6: ketuk dua kali tidak boleh menutup halaman di bawah form', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t, overrides: [transactionRepositoryProvider.overrideWithValue(SlowTxRepo())]);
      await t.tap(find.text('Catat'));
      await settle(t);
      await t.enterText(field(0), '15000');
      await choose(t, 'Pilih Kategori', 'Makan');
      final b = find.widgetWithText(ElevatedButton, 'Catat Transaksi');
      await reveal(t, b);
      await t.tap(b);
      await t.tap(b, warnIfMissed: false);
      final errs = await collectErrors(t, () => settle(t));
      final ex = t.takeException();
      expect(find.text('Beranda').evaluate().isNotEmpty && ex == null && errs.isEmpty, isTrue,
          reason: 'exception=$ex errs=$errs beranda=${find.text('Beranda').evaluate().length}');
    });

    auditTest('BUG T7: tombol kembali saat menyimpan tidak boleh menutup halaman di bawah form', (t) async {
      phone(t);
      await seed(t);
      await launchApp(t, overrides: [transactionRepositoryProvider.overrideWithValue(SlowTxRepo())]);
      await t.tap(find.text('Catat'));
      await settle(t);
      await t.enterText(field(0), '15000');
      await choose(t, 'Pilih Kategori', 'Makan');
      final b = find.widgetWithText(ElevatedButton, 'Catat Transaksi');
      await reveal(t, b);
      await t.tap(b);
      await t.pump();
      await t.binding.handlePopRoute(); // sheet mulai menutup
      await t.pump(const Duration(milliseconds: 10));
      final errs = await collectErrors(t, () async {
        // DB selesai (100 ms) ketika animasi tutup masih berjalan (mounted == true)
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 15));
        }
        await settle(t);
      });
      final ex = t.takeException();
      expect((await allTx(t)).length, 1);
      expect(find.text('Beranda').evaluate().isNotEmpty && ex == null && errs.isEmpty, isTrue,
          reason: 'exception=$ex errs=$errs beranda=${find.text('Beranda').evaluate().length}');
    });
  });
}

Future<void> tapTab(WidgetTester t, String label) async {
  await t.tap(find.text(label).hitTestable().last);
  await settle(t);
}

Future<void> openDetailFromHome(WidgetTester t, String amountText) async {
  final item = find.descendant(of: find.byType(SliverList), matching: find.textContaining(amountText));
  for (var i = 0; i < 10 && item.hitTestable().evaluate().isEmpty; i++) {
    await t.drag(find.byType(CustomScrollView).hitTestable().first, const Offset(0, -120));
    await t.pump(const Duration(milliseconds: 400));
  }
  await t.tap(item.hitTestable().first);
  await settle(t);
  expect(find.text('Waktu Transaksi'), findsOneWidget, reason: 'dialog detail tidak terbuka');
}

Future<void> recordExpense(WidgetTester t, String amount) async {
  await t.tap(find.text('Catat'));
  await settle(t);
  await t.enterText(field(0), amount);
  await choose(t, 'Pilih Kategori', 'Makan');
  await tapButton(t, 'Catat Transaksi');
}

Future<WalletModel> loadWallet(WidgetTester t, String id) async {
  late WalletModel w;
  await t.runAsync(() async => w = (await WalletRepository().getById(id))!);
  return w;
}

Future<DailyBudgetModel> loadBudget(WidgetTester t, String id) async {
  late DailyBudgetModel b;
  await t.runAsync(() async => b = (await BudgetRepository().getById(id, forLocalDate: _d(DateTime.now())))!);
  return b;
}
