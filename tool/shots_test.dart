// Alat bantu: memotret layar asli aplikasi ke PNG.
// Dijalankan oleh .github/workflows/v2-tests.yml, hasilnya artefak "foto-layar".
// Opsi: --dart-define=MODE=dark|light|both  --dart-define=SCALE=1.5  --dart-define=SMALL=true (360x640)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/app.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';

import '../test/support/pump_until_done.dart';

const outDir = String.fromEnvironment('OUT');
const mode = String.fromEnvironment('MODE', defaultValue: 'both');
const small = bool.fromEnvironment('SMALL');
final scale = double.parse(const String.fromEnvironment('SCALE', defaultValue: '1'));

Future<void> loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final l = FontLoader(name);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  const jakarta = 'assets/fonts/PlusJakartaSans';
  await family('PlusJakartaSans', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) '$jakarta-$w.ttf',
  ]);
  await family('MaterialIcons', [
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  ]);
}

String d(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// Data mirip milik pengguna: 6 dompet, 8 kuota, 15 kategori pengeluaran, dua bulan transaksi.
Future<void> seed() async {
  final db = await DatabaseHelper.instance.database;
  final now = DateTime.now();
  final iso = now.toUtc().toIso8601String();
  Future<String> cat(String name, String type) async =>
      (await db.query('categories', where: 'name = ? AND type = ?', whereArgs: [name, type])).first['id'] as String;

  final batch = db.batch();
  final tunai = (await db.query('wallets')).first['id'] as String;
  batch.update('wallets', {'opening_balance': 450000});
  void wallet(String id, String name, String type, int open, [int archived = 0]) => batch.insert('wallets', {
        'id': id, 'name': name, 'type': type, 'opening_balance': open, 'color': '#0A0A0A',
        'icon': 'wallet', 'is_archived': archived, 'created_at': iso, 'updated_at': iso,
      });
  wallet('bca', 'BCA', 'bank', 4250000);
  wallet('gopay', 'GoPay', 'e-wallet', 175000);
  wallet('shopee', 'ShopeePay', 'e-wallet', 60000);
  wallet('jago', 'Bank Jago Kantong Tabungan', 'bank', 8000000);
  wallet('paylater', 'Paylater', 'other', -350000);
  wallet('emas', 'Tabungan emas', 'other', 2500000);
  wallet('lama', 'Dana', 'e-wallet', 0, 1);

  void category(String id, String name, String icon) => batch.insert('categories', {
        'id': id, 'name': name, 'type': 'expense', 'icon': icon, 'color': '#0A0A0A',
        'is_archived': 0, 'created_at': iso, 'updated_at': iso,
      });
  category('kopi', 'Kopi', 'food');
  category('kos', 'Kos', 'home');
  category('laundry', 'Laundry', 'other');
  category('pulsa', 'Pulsa & Internet', 'bill');
  category('ortu', 'Kirim orang tua', 'gift');
  category('skin', 'Perawatan diri', 'health');
  category('tt', 'Tidak Tercatat', 'other');

  final start = d(DateTime(now.year, now.month - 2, 1));
  void quota(String id, String name, int limit, String period, [int active = 1]) => batch.insert('daily_budgets', {
        'id': id, 'name': name, 'daily_limit': limit, 'start_date': start, 'period': period,
        'is_active': active, 'created_at': iso, 'updated_at': iso,
      });
  quota('q-kos', 'Kos', 1200000, 'monthly');
  quota('q-net', 'Internet & Pulsa', 300000, 'monthly');
  quota('q-trans', 'Transport', 22000, 'daily');
  quota('q-makan', 'Makan', 50000, 'daily');
  quota('q-kopi', 'Kopi', 400000, 'monthly');
  quota('q-laundry', 'Laundry', 120000, 'monthly');
  quota('q-ortu', 'Kirim orang tua', 1000000, 'monthly');
  quota('q-game', 'Game', 100000, 'monthly', 0);

  final food = await cat('Makanan & Minuman', 'expense');
  final trans = await cat('Transportasi', 'expense');
  final shop = await cat('Belanja', 'expense');
  final fun = await cat('Hiburan', 'expense');
  final health = await cat('Kesehatan', 'expense');
  final gaji = await cat('Gaji', 'income');
  final free = await cat('Freelance', 'income');

  var n = 0;
  void tx(int daysAgo, int h, int m, String type, int amount,
      {String? c, String? w, String? b, String? src, String? dst, String? note}) {
    final day = now.subtract(Duration(days: daysAgo));
    final t = DateTime(day.year, day.month, day.day, h, m);
    batch.insert('transactions', {
      'id': 'tx${n++}', 'type': type, 'amount': amount, 'category_id': c, 'wallet_id': w,
      'source_wallet_id': src, 'destination_wallet_id': dst, 'budget_id': b,
      'occurred_at': t.toIso8601String(), 'local_date': d(t), 'note': note,
      'created_at': iso, 'updated_at': iso,
    });
  }

  tx(0, 7, 45, 'expense', 22000, c: food, w: 'gopay', b: 'q-makan', note: 'Sarapan bubur ayam');
  tx(0, 9, 10, 'expense', 18000, c: 'kopi', w: tunai, b: 'q-kopi', note: 'Kopi susu gula aren');
  tx(0, 12, 30, 'expense', 25000, c: food, w: 'gopay', b: 'q-makan', note: 'Makan siang nasi padang');
  tx(0, 17, 20, 'expense', 24000, c: trans, w: 'gopay', b: 'q-trans', note: 'Ojol pulang kantor');
  tx(0, 15, 0, 'income', 850000, c: free, w: 'bca', note: 'Desain logo klien');
  tx(0, 10, 5, 'transfer', 200000, src: 'bca', dst: 'gopay', note: 'Top up GoPay');
  tx(0, 18, 0, 'expense', 12000, w: tunai, note: 'Koreksi Saldo');
  tx(1, 12, 15, 'expense', 42000, c: food, w: 'gopay', b: 'q-makan', note: 'Ayam geprek');
  tx(1, 19, 0, 'expense', 125000, c: shop, w: 'bca', note: 'Belanja bulanan');
  tx(1, 18, 30, 'expense', 30000, c: trans, w: tunai, b: 'q-trans', note: 'Bensin');
  tx(2, 20, 0, 'expense', 65000, c: fun, w: 'bca', note: 'Nonton bioskop');
  tx(2, 8, 0, 'expense', 35000, c: 'laundry', w: tunai, b: 'q-laundry');
  tx(3, 8, 0, 'expense', 300000, c: 'pulsa', w: 'bca', b: 'q-net', note: 'Wifi bulanan');
  tx(4, 10, 0, 'expense', 1200000, c: 'kos', w: 'bca', b: 'q-kos', note: 'Bayar kos');
  tx(4, 9, 0, 'income', 5500000, c: gaji, w: 'bca', note: 'Gaji bulanan');
  tx(5, 16, 0, 'expense', 500000, c: 'ortu', w: 'bca', b: 'q-ortu');
  tx(6, 13, 0, 'expense', 55000, c: food, w: tunai, b: 'q-makan', note: 'Makan bareng teman');
  tx(7, 11, 0, 'expense', 89000, c: 'skin', w: 'shopee', note: 'Sunscreen');
  tx(8, 11, 0, 'expense', 76000, c: health, w: tunai, note: 'Obat flu');
  tx(9, 11, 0, 'expense', 15000, c: 'tt', w: tunai);
  for (var i = 10; i < 62; i++) {
    tx(i, 12, (i * 7) % 60, 'expense', 18000 + (i * 3700) % 34000, c: food, w: 'gopay', b: 'q-makan');
    if (i % 2 == 0) tx(i, 9, 5, 'expense', 15000 + (i * 1300) % 12000, c: 'kopi', w: tunai, b: 'q-kopi');
    if (i % 3 == 0) tx(i, 18, 5, 'expense', 12000 + (i * 1700) % 15000, c: trans, w: 'gopay', b: 'q-trans');
    if (i % 9 == 0) tx(i, 20, 5, 'expense', 95000 + (i * 9100) % 160000, c: shop, w: 'bca');
  }
  tx(34, 9, 0, 'income', 5500000, c: gaji, w: 'bca', note: 'Gaji bulanan');
  tx(35, 10, 0, 'expense', 1200000, c: 'kos', w: 'bca', b: 'q-kos', note: 'Bayar kos');
  await batch.commit(noResult: true);
}

Future<void> settle(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

final _root = GlobalKey();
late String _suffix;

Future<void> shot(WidgetTester t, String name) async {
  await settle(t);
  await t.runAsync(() async {
    final b = _root.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$outDir/$name$_suffix.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label).hitTestable().first);
  await settle(t);
}

/// Menggulir daftar utama ke bawah sejauh [dy].
Future<void> scroll(WidgetTester t, double dy) async {
  await t.drag(find.byType(Scrollable).hitTestable().first, Offset(0, -dy));
  await settle(t);
}

Future<void> closeSheet(WidgetTester t) async {
  await t.tap(find.byIcon(Icons.close_rounded).hitTestable().last);
  await settle(t);
}

Future<void> historySteps(WidgetTester t) async {
  await t.tap(find.byIcon(Icons.tune_rounded).hitTestable().first);
  await shot(t, 'riwayat_filter');
  await tap(t, 'Bulan ini');
  await tap(t, 'Terapkan filter');
  await shot(t, 'riwayat_filter_aktif');
  await t.enterText(find.byType(TextField).hitTestable().first, 'zzz');
  await shot(t, 'riwayat_kosong');
}

Future<void> walletSteps(WidgetTester t) async {
  await scroll(t, -3000);
  if (small) await scroll(t, 350);
  await tap(t, 'BCA');
  await shot(t, 'dompet_opsi');
  await tap(t, 'Edit Dompet');
  await shot(t, 'dompet_edit');
  await t.enterText(find.byType(TextFormField).hitTestable().last, '-50000');
  await shot(t, 'dompet_koreksi');
  await closeSheet(t);
  await tap(t, 'BCA');
  await tap(t, 'Hapus Dompet');
  await shot(t, 'dompet_konfirmasi_hapus');
  await tap(t, 'Batal');
  await scroll(t, -3000);
  await tap(t, 'Diarsipkan');
  await shot(t, 'dompet_arsip');
}

Future<void> categorySteps(WidgetTester t) async {
  await scroll(t, -3000);
  final donut = find.byWidgetPredicate((w) => w is CustomPaint && w.size == const Size(240, 240));
  await t.tapAt(t.getCenter(donut) + const Offset(97, 0));
  await shot(t, 'kategori_irisan');
  await t.tap(find.byTooltip('Lihat grafik batang').hitTestable());
  await shot(t, 'kategori_batang');
  await tap(t, 'Kelola Kategori');
  await shot(t, 'kategori_kelola');
  await tap(t, 'Tambah');
  await shot(t, 'kategori_form');
  await closeSheet(t);
  if (small) await scroll(t, 350);
  await t.tap(find.byIcon(Icons.more_vert_rounded).hitTestable().first);
  await shot(t, 'kategori_opsi');
  await tap(t, 'Arsipkan Kategori');
  await shot(t, 'kategori_konfirmasi_arsip');
}

Future<void> reportSteps(WidgetTester t) async {
  await t.tap(find.byTooltip('Laporan'));
  await shot(t, 'laporan');
  await scroll(t, 500);
  await shot(t, 'laporan_bawah');
  await scroll(t, 1500);
  await shot(t, 'laporan_kategori');
  await t.tap(find.byType(BackButton));
  await settle(t);
  await t.tap(find.byTooltip(RegExp('^Pengingat mencatat')));
  await shot(t, 'pengingat');
  await closeSheet(t);
  await t.tap(find.byTooltip(RegExp('^Cadangan & sinkronisasi')));
  await shot(t, 'sinkron');
  await t.ensureVisible(find.text('Pulihkan dari cadangan'));
  await settle(t);
  await tap(t, 'Pulihkan dari cadangan');
  await shot(t, 'sinkron_pulihkan');
  await tap(t, 'Batal');
  await closeSheet(t);
}

Future<void> steps(WidgetTester t) async {
  await reportSteps(t);
  await shot(t, 'beranda');
  await scroll(t, 500);
  await shot(t, 'beranda_bawah');
  await t.tap(find.byType(FloatingActionButton).hitTestable().first);
  await shot(t, 'form_catat');
  await closeSheet(t);
  for (final tab in ['Riwayat', 'Dompet', 'Kuota', 'Kategori']) {
    await tap(t, tab);
    await shot(t, tab.toLowerCase());
    await scroll(t, 500);
    await shot(t, '${tab.toLowerCase()}_bawah');
    if (tab == 'Riwayat') await historySteps(t);
    if (tab == 'Kategori') await categorySteps(t);
    if (tab == 'Dompet') await walletSteps(t);
  }
}

void main() {
  for (final dark in [if (mode != 'light') true, if (mode != 'dark') false]) {
    testWidgets('shots dark=$dark', (t) async {
      _suffix = '${dark ? '_dark' : '_light'}${small ? '_kecil' : ''}${scale == 1 ? '' : '_x$scale'}';
      await t.runAsync(() async {
        Directory(outDir).createSync(recursive: true);
        await loadFonts();
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfiNoIsolate;
        await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('tally_shot_').path);
        await initializeDateFormatting('id_ID', null);
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({'theme_mode': dark ? 'dark' : 'light'});
        await seed();
      });
      const size = small ? Size(360, 640) : Size(392, 873);
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      t.view.padding = const FakeViewPadding(top: 60, bottom: 40);
      t.view.viewPadding = const FakeViewPadding(top: 60, bottom: 40);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      // Bayangan asli; bawaan tes menggantinya dengan garis hitam.
      debugDisableShadows = false;
      await t.pumpWidget(RepaintBoundary(
        key: _root,
        child: ProviderScope(
          overrides: [
            cachedGoogleUserProvider.overrideWith((ref) async => {'email': 'demo@tally.app', 'name': 'Demo'}),
          ],
          child: const TallyApp(),
        ),
      ));
      await t.pump(const Duration(milliseconds: 1100));
      await settle(t);
      try {
        await steps(t);
      } finally {
        debugDisableShadows = true;
        await t.pumpWidget(const SizedBox());
        await settle(t);
        await pumpUntilDone(t, () => DatabaseHelper.instance.closeDatabase());
        await t.pump(const Duration(seconds: 11));
      }
    });
  }
}
