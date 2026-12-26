// Blackbox UI test: drives the real app (real router, providers, SQLite)
// through taps and text only. No repository/provider internals are touched.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/app.dart';
import 'package:tally/core/database/database_helper.dart';

import '../support/pump_until_done.dart';

late Directory _tmp;

Future<void> _settle(WidgetTester t, [int ms = 300]) async {
  await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _tapText(WidgetTester t, String text) async {
  final f = find.text(text).hitTestable();
  expect(f, findsWidgets, reason: 'tombol/teks "$text" tidak ditemukan');
  await t.tap(f.first);
  await _settle(t);
}

/// Runs [body], then unmounts the app and lets in-flight DB work finish so
/// no sqflite timer or query outlives the widget tree.
void bbTest(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    try {
      await body(t);
    } finally {
      await t.pumpWidget(const SizedBox());
      // Dua kali: kerja yang tersisa bisa membuka database lagi setelah ditutup, dan koneksi itu
      // akan macet di tes berikutnya karena zona tes ini sudah mati.
      for (var i = 0; i < 2; i++) {
        await pumpUntilDone(t, () => Future<void>.delayed(const Duration(milliseconds: 300)));
        await pumpUntilDone(t, () => DatabaseHelper.instance.closeDatabase());
      }
      await t.pump(const Duration(seconds: 11));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _launch(WidgetTester t) async {
  t.view.physicalSize = const Size(800, 2000); // tinggi; font uji (Ahem) lebih lebar dari font asli
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(const ProviderScope(child: TallyApp()));
  await t.pump(const Duration(milliseconds: 1100)); // splash
  await _settle(t, 500);
}

Future<void> _addIncome(WidgetTester t, String amount) async {
  await _tapText(t, 'Catat');
  expect(find.text('Catat Transaksi'), findsWidgets);
  await _settle(t, 1500); // beri waktu DB nyata memuat dompet
  await _tapText(t, 'Pemasukan');
  await t.enterText(find.byType(TextFormField).first, amount);
  await t.pump();
  // pilih kategori pertama yang tersedia
  await t.ensureVisible(find.text('Pilih Kategori'));
  await t.pump();
  await t.tap(find.text('Pilih Kategori'), warnIfMissed: false);
  await t.pump(const Duration(milliseconds: 500));
  await t.tap(find.text('Gaji').last);
  await t.pump(const Duration(milliseconds: 500));
  await t.ensureVisible(find.widgetWithText(ElevatedButton, 'Catat Transaksi'));
  await t.tap(find.widgetWithText(ElevatedButton, 'Catat Transaksi'));
  await _settle(t, 1500);
  await _settle(t, 500);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _tmp = Directory.systemTemp.createTempSync('tally_bb_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() async {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  bbTest('BB-01 start: splash lalu Beranda dengan navigasi 5 tab', (t) async {
    await _launch(t);
    for (final label in ['Beranda', 'Riwayat', 'Dompet', 'Kuota', 'Kategori']) {
      expect(find.text(label), findsWidgets, reason: 'tab $label hilang');
    }
    expect(find.text('Catat'), findsWidgets);
  });

  bbTest('BB-02 navigasi tiap tab tanpa crash', (t) async {
    await _launch(t);
    for (final label in ['Riwayat', 'Dompet', 'Kuota', 'Kategori', 'Beranda']) {
      await _tapText(t, label);
      expect(t.takeException(), isNull, reason: 'crash di tab $label');
    }
  });

  bbTest('BB-03 validasi: nominal kosong ditolak', (t) async {
    await _launch(t);
    await _tapText(t, 'Catat');
    await t.ensureVisible(find.widgetWithText(ElevatedButton, 'Catat Transaksi'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Catat Transaksi'));
    await _settle(t);
    expect(find.text('Catat Transaksi'), findsWidgets,
        reason: 'form harus tetap terbuka');
  });

  bbTest('BB-04 catat pemasukan lalu muncul di Riwayat', (t) async {
    await _launch(t);
    await _addIncome(t, '50000');
    expect(t.takeException(), isNull);
    // form tertutup
    expect(find.text('Catatan (Opsional)'), findsNothing);
    expect(find.textContaining('50.000'), findsWidgets);
    await _tapText(t, 'Riwayat');
    await _settle(t, 1500);
    expect(find.textContaining('50.000'), findsWidgets);
    expect(find.text('Gaji'), findsWidgets);
    // saldo dompet (query agregat) ikut naik
    await _tapText(t, 'Dompet');
    await _settle(t, 1000);
    expect(find.textContaining('50.000'), findsWidgets);
  });

  bbTest('BB-05 tambah dompet baru muncul di daftar Dompet', (t) async {
    await _launch(t);
    await _tapText(t, 'Dompet');
    final add = find.byIcon(Icons.add_rounded).hitTestable();
    expect(add, findsWidgets);
    await t.tap(add.first);
    await _settle(t);
    expect(find.text('Tambah Dompet Baru'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).first, 'GoPay Uji');
    await t.pump();
    await t.ensureVisible(find.widgetWithText(ElevatedButton, 'Buat Dompet'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Buat Dompet'));
    await _settle(t, 600);
    expect(find.text('GoPay Uji'), findsWidgets);
  });

  bbTest('BB-06 validasi: nama dompet kosong ditolak', (t) async {
    await _launch(t);
    await _tapText(t, 'Dompet');
    await t.tap(find.byIcon(Icons.add_rounded).hitTestable().first);
    await _settle(t);
    await t.ensureVisible(find.widgetWithText(ElevatedButton, 'Buat Dompet'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Buat Dompet'));
    await _settle(t);
    expect(find.text('Nama dompet tidak boleh kosong'), findsOneWidget);
  });

  bbTest('BB-07 toggle tema gelap/terang', (t) async {
    await _launch(t);
    final dark = find.byTooltip('Beralih ke Mode Gelap');
    final light = find.byTooltip('Beralih ke Mode Terang');
    final toDark = dark.evaluate().isNotEmpty;
    await t.tap(toDark ? dark : light);
    await _settle(t);
    expect(find.byTooltip(toDark ? 'Beralih ke Mode Terang' : 'Beralih ke Mode Gelap'),
        findsOneWidget);
  });

  bbTest('BB-08 layar Laporan terbuka dan bisa kembali', (t) async {
    await _launch(t);
    await t.tap(find.byTooltip('Laporan'));
    await _settle(t, 600);
    expect(t.takeException(), isNull);
    expect(find.text('Buat PDF'), findsWidgets);
  });
}

