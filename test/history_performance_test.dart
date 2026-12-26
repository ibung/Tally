// Riwayat dengan ribuan transaksi: mencetak waktunya, dan memastikan hanya baris yang terlihat
// yang dibangun. Batas waktunya longgar karena mesin tes jauh berbeda dari HP.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/history/presentation/history_screen.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/widgets/transaction_row.dart';

const _total = 5000;

Future<void> _seed() async {
  final db = await DatabaseHelper.instance.database;
  final wallet = (await db.query('wallets')).first['id'] as String;
  final categories = (await db.query('categories', where: "type = 'expense'"))
      .map((row) => row['id'] as String)
      .toList();
  final now = DateTime.now();
  final batch = db.batch();
  for (var i = 0; i < _total; i++) {
    // 500 transaksi hari ini, sisanya sepuluh per hari.
    final daysAgo = i < 500 ? 0 : 1 + (i - 500) ~/ 10;
    final at = DateTime(now.year, now.month, now.day - daysAgo, 12, i % 60);
    batch.insert('transactions', {
      'id': 'tx$i',
      'type': 'expense',
      'amount': 1000 + i,
      'category_id': categories[i % categories.length],
      'wallet_id': wallet,
      'occurred_at': at.toIso8601String(),
      'local_date': DateFormatter.toLocalDate(at),
      'note': 'catatan $i',
      'created_at': at.toUtc().toIso8601String(),
      'updated_at': at.toUtc().toIso8601String(),
    });
  }
  await batch.commit(noResult: true);
}

void main() {
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = Directory.systemTemp.createTempSync('tally_perf_');
    await databaseFactory.setDatabasesPath(dir.path);
    await initializeDateFormatting('id_ID', null);
  });

  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('5.000 transaksi: kueri, tampil pertama, dan gulir cepat', (t) async {
    t.view.physicalSize = const Size(392, 873);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final query = Stopwatch();
    await t.runAsync(() async {
      await _seed();
      query.start();
      final all = await TransactionRepository().getAll();
      query.stop();
      expect(all, hasLength(_total));
    });

    try {
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: HistoryScreen())));
      final rows = find.byType(TransactionRow, skipOffstage: false);
      var first = Duration.zero;
      for (var i = 0; i < 400 && rows.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        final frame = Stopwatch()..start();
        await t.pump(const Duration(milliseconds: 16));
        first = frame.elapsed;
      }
      // Biarkan dompet dan kategori selesai dimuat, supaya tidak ikut terukur saat menggulir.
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('5.000 Transaksi'), findsOneWidget);
      final built = rows.evaluate().length;
      expect(built, inInclusiveRange(1, 40), reason: 'baris di luar layar ikut dibangun');

      final container = ProviderScope.containerOf(t.element(find.byType(HistoryScreen)));
      final items = container.read(historyItemsProvider);
      final list = find.byType(CustomScrollView);
      final scroll = t
          .state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first)
          .position;
      final frames = <int>[];
      await t.fling(list, const Offset(0, -600), 8000);
      for (var i = 0; i < 300 && scroll.isScrollingNotifier.value; i++) {
        final frame = Stopwatch()..start();
        await t.pump(const Duration(milliseconds: 16));
        frames.add(frame.elapsedMicroseconds);
      }
      expect(scroll.pixels, greaterThan(2000));
      expect(rows.evaluate().length, lessThan(40));
      expect(identical(container.read(historyItemsProvider), items), isTrue,
          reason: 'menggulir tidak boleh mengelompokkan ulang');

      frames.sort();
      String ms(int micros) => (micros / 1000).toStringAsFixed(1);
      debugPrint('RIWAYAT $_total transaksi: kueri ${query.elapsedMilliseconds} ms, '
          'frame pertama berisi daftar ${ms(first.inMicroseconds)} ms ($built baris dibangun), '
          'gulir ${scroll.pixels.round()} px dalam ${frames.length} frame: '
          'median ${ms(frames[frames.length ~/ 2])} ms, terlama ${ms(frames.last)} ms');

      expect(query.elapsed, lessThan(const Duration(seconds: 5)));
      expect(first, lessThan(const Duration(seconds: 5)));
      expect(frames[frames.length ~/ 2], lessThan(200000));
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.runAsync(() => DatabaseHelper.instance.closeDatabase());
      await t.pump(const Duration(seconds: 11));
    }
  });
}
