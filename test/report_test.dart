import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/services/report_pdf_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/amount_change.dart';
import 'package:tally/core/utils/percent.dart';
import 'package:tally/features/reports/presentation/providers/report_providers.dart';
import 'package:tally/features/reports/presentation/report_preview_screen.dart';
import 'package:tally/features/reports/presentation/reports_screen.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/widgets/ui.dart';

int _seq = 0;

TransactionModel _tx(
  TransactionType type,
  int amount,
  DateTime at, {
  String? categoryId,
  String? categoryName,
  String? walletId = 'w1',
  String? walletName = 'Tunai',
  String? note,
}) {
  final day =
      '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
  return TransactionModel(
    id: 't${_seq++}',
    type: type,
    amount: amount,
    categoryId: categoryId,
    categoryName: categoryName,
    walletId: walletId,
    walletName: walletName,
    occurredAt: at,
    localDate: day,
    note: note,
    createdAt: at,
    updatedAt: at,
  );
}

ByteData _font(String name) {
  final bytes = File('assets/fonts/$name').readAsBytesSync();
  return ByteData.sublistView(bytes);
}

Future<Uint8List> _pdf(ReportData data, {bool includeDetails = true}) {
  return ReportPdfService.build(
    data,
    regularFont: _font('Roboto-Regular.ttf'),
    boldFont: _font('Roboto-Bold.ttf'),
    includeDetails: includeDetails,
  );
}

class _FakeTransactionRepository implements TransactionRepository {
  final List<TransactionModel> transactions;
  final List<int> limits = [];

  _FakeTransactionRepository(this.transactions);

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
    limits.add(limit);
    return transactions
        .where((t) =>
            t.localDate.compareTo(startDate!) >= 0 &&
            t.localDate.compareTo(endDate!) <= 0)
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedToday extends TodayNotifier {
  @override
  DateTime build() => DateTime(2026, 11, 10);
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  group('ReportPeriod.previous', () {
    (String, String) range(ReportPeriod p) => (p.startKey, p.endKey);

    test('bulan berjalan dibandingkan dengan tanggal yang sama bulan lalu', () {
      final p = ReportPeriod.thisMonth(DateTime(2026, 11, 7));
      expect(range(p.previous), ('2026-10-01', '2026-10-07'));
    });

    test('bulan penuh dibandingkan dengan bulan penuh sebelumnya', () {
      final p = ReportPeriod.lastMonth(DateTime(2026, 4, 15));
      expect(range(p), ('2026-03-01', '2026-03-31'));
      expect(range(p.previous), ('2026-02-01', '2026-02-28'));
    });

    test('30 Mar berjalan tidak meluap melewati akhir Februari', () {
      final p = ReportPeriod(
        start: DateTime(2026, 3, 1),
        end: DateTime(2026, 3, 30),
      );
      expect(range(p.previous), ('2026-02-01', '2026-02-28'));
    });

    test('Januari melintasi tahun', () {
      final p = ReportPeriod.thisMonth(DateTime(2026, 1, 10));
      expect(range(p.previous), ('2025-12-01', '2025-12-10'));
    });

    test('tahun berjalan dibandingkan dengan tanggal yang sama tahun lalu', () {
      final p = ReportPeriod.thisYear(DateTime(2028, 2, 29));
      expect(range(p.previous), ('2027-01-01', '2027-02-28'));
    });

    test('rentang bebas memakai jumlah hari yang sama tepat sebelumnya', () {
      final p = ReportPeriod(
        start: DateTime(2026, 11, 10),
        end: DateTime(2026, 11, 14),
      );
      expect(p.dayCount, 5);
      expect(range(p.previous), ('2026-11-05', '2026-11-09'));
    });
  });

  group('ReportData.compute', () {
    final period = ReportPeriod(
      start: DateTime(2026, 11, 1),
      end: DateTime(2026, 11, 10),
    );

    ReportData compute(
      List<TransactionModel> current, [
      List<TransactionModel> previous = const [],
    ]) =>
        ReportData.compute(
          period: period,
          transactions: current,
          previousTransactions: previous,
          generatedAt: DateTime(2026, 11, 10, 12),
        );

    test('transfer dan koreksi saldo tidak dihitung', () {
      final data = compute([
        _tx(TransactionType.expense, 50000, DateTime(2026, 11, 2)),
        _tx(TransactionType.income, 100000, DateTime(2026, 11, 2)),
        _tx(TransactionType.transfer, 999000, DateTime(2026, 11, 2)),
        _tx(TransactionType.expense, 777000, DateTime(2026, 11, 3),
            note: 'Koreksi Saldo'),
        _tx(TransactionType.income, 888000, DateTime(2026, 11, 3),
            note: 'Koreksi Saldo'),
      ]);
      expect(data.totalExpense, 50000);
      expect(data.totalIncome, 100000);
      expect(data.net, 50000);
      expect(data.savingsRate, 0.5);
      expect(data.largestExpense!.amount, 50000);
    });

    test('kategori dikelompokkan, diurutkan, dan totalnya cocok', () {
      final data = compute([
        _tx(TransactionType.expense, 20000, DateTime(2026, 11, 2),
            categoryId: 'food', categoryName: 'Makan'),
        _tx(TransactionType.expense, 10000, DateTime(2026, 11, 1),
            categoryId: 'food', categoryName: 'Makan'),
        _tx(TransactionType.expense, 90000, DateTime(2026, 11, 3),
            categoryId: 'fun', categoryName: 'Hiburan'),
        _tx(TransactionType.expense, 5000, DateTime(2026, 11, 3)),
      ]);
      final lines = data.expenseCategories;
      expect(lines.map((l) => l.name), ['Hiburan', 'Makan', 'Tanpa Kategori']);
      expect(lines[1].total, 30000);
      expect(lines[1].count, 2);
      expect(lines[1].share, closeTo(30000 / 125000, 1e-9));
      expect(lines.fold<int>(0, (a, l) => a + l.total), data.totalExpense);
      // Rincian urut dari yang paling lama
      expect(lines[1].transactions.first.amount, 10000);
    });

    test('kategori dibandingkan dengan periode pembanding berdasarkan id', () {
      final data = compute(
        [
          _tx(TransactionType.expense, 30000, DateTime(2026, 11, 2),
              categoryId: 'food', categoryName: 'Makan'),
          _tx(TransactionType.expense, 5000, DateTime(2026, 11, 2),
              categoryId: 'new', categoryName: 'Baru'),
        ],
        [
          _tx(TransactionType.expense, 20000, DateTime(2026, 10, 2),
              categoryId: 'food', categoryName: 'Makan'),
        ],
      );
      expect(data.previousExpense, 20000);
      expect(data.expenseCategories[0].previousTotal, 20000);
      expect(data.expenseCategories[1].previousTotal, isNull);
    });

    test('tren harian mengisi hari kosong dan totalnya cocok', () {
      final data = compute([
        _tx(TransactionType.expense, 1000, DateTime(2026, 11, 1, 8)),
        _tx(TransactionType.expense, 2000, DateTime(2026, 11, 1, 20)),
        _tx(TransactionType.expense, 4000, DateTime(2026, 11, 10)),
      ]);
      expect(data.trendIsMonthly, isFalse);
      expect(data.trend, hasLength(10));
      expect(data.trend.first.total, 3000);
      expect(data.trend[1].total, 0);
      expect(data.trend.last.total, 4000);
      expect(data.peakExpenseDay!.date, DateTime(2026, 11, 10));
      expect(data.averageDailyExpense, 700);
    });

    test('rentang lebih dari 31 hari dikelompokkan per bulan', () {
      final data = ReportData.compute(
        period: ReportPeriod(
          start: DateTime(2026, 1, 15),
          end: DateTime(2026, 3, 10),
        ),
        transactions: [
          _tx(TransactionType.expense, 1000, DateTime(2026, 1, 20)),
          _tx(TransactionType.expense, 2000, DateTime(2026, 3, 9)),
        ],
        previousTransactions: const [],
        generatedAt: DateTime(2026, 3, 10),
      );
      expect(data.trendIsMonthly, isTrue);
      expect(data.trend.map((p) => p.total), [1000, 0, 2000]);
    });

    test('periode kosong aman', () {
      final data = compute(const []);
      expect(data.isEmpty, isTrue);
      expect(data.savingsRate, isNull);
      expect(data.peakExpenseDay, isNull);
      expect(data.largestExpense, isNull);
    });
  });

  group('AmountChange', () {
    test('naik, turun, tetap, dan baru', () {
      expect(AmountChange.between(1125, 1000).sentence, 'Naik 12,5%');
      expect(AmountChange.between(875, 1000).sentence, 'Turun 12,5%');
      expect(AmountChange.between(1000, 1000).sentence, 'Tetap');
      expect(AmountChange.between(0, 1000).sentence, 'Turun 100,0%');
      expect(AmountChange.between(1000, 0).sentence, 'Baru');
    });

    test('perubahan sangat kecil dan sangat besar tetap terbaca', () {
      expect(AmountChange.between(1000001, 1000000).sentence, 'Naik <0,1%');
      expect(AmountChange.between(999999999999, 1).sentence, 'Naik >999%');
    });

    test('tanpa transaksi di periode sebelumnya tidak ada perbandingan', () {
      ReportData data(List<TransactionModel> previous) => ReportData.compute(
            period: ReportPeriod(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 10)),
            transactions: [_tx(TransactionType.expense, 5000, DateTime(2026, 11, 2))],
            previousTransactions: previous,
            generatedAt: DateTime(2026, 11, 10),
          );
      final empty = data(const []);
      expect(empty.hasPrevious, isFalse);
      expect(empty.changeOf(empty.totalExpense, empty.previousExpense).sentence, '-');

      final incomeOnly = data([_tx(TransactionType.income, 9000, DateTime(2026, 10, 2))]);
      expect(incomeOnly.hasPrevious, isTrue);
      expect(
        incomeOnly.changeOf(incomeOnly.totalExpense, incomeOnly.previousExpense).sentence,
        'Baru',
      );
    });
  });

  group('ReportPdfService', () {
    final period = ReportPeriod(
      start: DateTime(2026, 11, 1),
      end: DateTime(2026, 11, 30),
    );

    void expectPdf(Uint8List bytes) {
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }

    test('nama file memuat rentang tanggal', () {
      expect(
        ReportPdfService.fileName(period),
        'Laporan-Tally-2026-11-01_2026-11-30.pdf',
      );
    });

    test('catatan beremoji dan sangat panjang tidak menggagalkan PDF',
        () async {
      final data = ReportData.compute(
        period: period,
        transactions: [
          _tx(TransactionType.expense, 25000, DateTime(2026, 11, 2),
              categoryId: 'food', categoryName: 'Makan 🍜', note: 'Bakso 🍜🔥'),
          _tx(TransactionType.expense, 1000, DateTime(2026, 11, 3),
              categoryId: '🍜', categoryName: '🍜', note: '🍜'),
          _tx(TransactionType.expense, 3000, DateTime(2026, 11, 4),
              note: 'sangat panjang ' * 200, walletName: null, walletId: null),
        ],
        previousTransactions: const [],
        generatedAt: DateTime(2026, 11, 30),
      );
      expectPdf(await _pdf(data));
    });

    test('hanya pemasukan, tanpa pengeluaran', () async {
      final data = ReportData.compute(
        period: period,
        transactions: [
          _tx(TransactionType.income, 25000, DateTime(2026, 11, 2)),
        ],
        previousTransactions: const [],
        generatedAt: DateTime(2026, 11, 30),
      );
      expectPdf(await _pdf(data));
    });

    test('banyak kategori bernama panjang tetap bisa dipecah antarhalaman',
        () async {
      for (final count in [20, 21, 80]) {
        final data = ReportData.compute(
          period: period,
          transactions: [
            for (var i = 0; i < count; i++)
              _tx(
                TransactionType.expense,
                1000 + i,
                DateTime(2026, 11, 2),
                categoryId: 'c$i',
                categoryName: 'Kategori dengan nama yang sangat panjang ' * 4,
              ),
          ],
          previousTransactions: const [],
          generatedAt: DateTime(2026, 11, 30),
        );
        expectPdf(await _pdf(data));
      }
    });

    test('nominal terbesar, nama panjang, dan rincian pemasukan tidak menggagalkan PDF', () async {
      final long = 'Nama yang sangat panjang sekali ' * 6;
      final data = ReportData.compute(
        period: period,
        transactions: [
          for (final type in [TransactionType.income, TransactionType.expense])
            for (var i = 0; i < 45; i++)
              _tx(type, 999999999999, DateTime(2026, 11, 1 + i % 30),
                  categoryId: 'c${i % 3}',
                  categoryName: '$long ${i % 3}',
                  walletId: 'w${i % 3}',
                  walletName: '$long ${i % 3}',
                  note: long),
        ],
        previousTransactions: [_tx(TransactionType.expense, 1, DateTime(2026, 10, 2))],
        generatedAt: DateTime(2026, 11, 30),
      );
      expectPdf(await _pdf(data));
    });

    test('ribuan transaksi melewati batas 20 halaman tanpa exception',
        () async {
      final data = ReportData.compute(
        period: ReportPeriod(
          start: DateTime(2026, 1, 1),
          end: DateTime(2026, 12, 31),
        ),
        transactions: [
          for (var i = 0; i < 3000; i++)
            _tx(
              TransactionType.expense,
              1000 + i,
              DateTime(2026, 1, 1 + i % 360),
              categoryId: 'c${i % 12}',
              categoryName: 'Kategori ${i % 12}',
              note: 'Transaksi $i',
            ),
        ],
        previousTransactions: const [],
        generatedAt: DateTime(2026, 12, 31),
      );
      expectPdf(await _pdf(data));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('ReportsScreen', () {
    Future<_FakeTransactionRepository> pump(
      WidgetTester tester,
      List<TransactionModel> transactions, {
      ReportPdfBuilder? pdfBuilder,
      double textScale = 1,
      bool dark = false,
    }) async {
      final repo = _FakeTransactionRepository(transactions);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transactionRepositoryProvider.overrideWithValue(repo),
            categorySwatchesProvider.overrideWithValue(const {}),
            todayProvider.overrideWith(_FixedToday.new),
            if (pdfBuilder != null) reportPdfBuilderProvider.overrideWithValue(pdfBuilder),
          ],
          child: MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const ReportsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    ElevatedButton pdfButton(WidgetTester tester) => tester.widget<ElevatedButton>(
          find.byWidgetPredicate((w) => w is ElevatedButton),
        );

    void useSize(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('mengambil semua transaksi tanpa batas 100 baris',
        (tester) async {
      final repo = await pump(tester, [
        for (var i = 0; i < 150; i++)
          _tx(TransactionType.expense, 1000, DateTime(2026, 11, 1),
              categoryId: 'food', categoryName: 'Makan'),
      ]);
      expect(repo.limits, isNotEmpty);
      expect(repo.limits, everyElement(-1));
      expect(find.text('Makan'), findsOneWidget);
      expect(pdfButton(tester).onPressed, isNotNull);
    });

    testWidgets('periode kosong menonaktifkan tombol PDF', (tester) async {
      await pump(tester, const []);
      expect(find.textContaining('Belum ada pemasukan'), findsOneWidget);
      expect(pdfButton(tester).onPressed, isNull);
    });

    testWidgets('pengeluaran naik berwarna buruk, pemasukan naik berwarna baik', (tester) async {
      useSize(tester, const Size(400, 1600));
      await pump(tester, [
        _tx(TransactionType.income, 2000, DateTime(2026, 11, 2)),
        _tx(TransactionType.expense, 3000, DateTime(2026, 11, 2)),
        _tx(TransactionType.income, 1000, DateTime(2026, 10, 2)),
        _tx(TransactionType.expense, 2000, DateTime(2026, 10, 2)),
      ]);
      final context = tester.element(find.text('Selisih'));
      Color? chip(String label) => tester.widget<TagChip>(find.widgetWithText(TagChip, label)).color;
      expect(chip('Naik 100,0%'), AppTheme.income(context));
      expect(chip('Naik 50,0%'), AppTheme.expense(context));
      expect(find.textContaining('Dibandingkan dengan'), findsOneWidget);
    });

    testWidgets('tanpa transaksi di periode sebelumnya tertulis "-" dan alasannya', (tester) async {
      useSize(tester, const Size(400, 1600));
      await pump(tester, [_tx(TransactionType.expense, 3000, DateTime(2026, 11, 2))]);
      expect(find.text('-'), findsNWidgets(2));
      expect(find.text('Baru'), findsNothing);
      expect(find.textContaining('belum ada pembandingnya'), findsOneWidget);
    });

    testWidgets('kategori pemasukan dan pengeluaran punya daftar dan persentase sendiri',
        (tester) async {
      useSize(tester, const Size(400, 2000));
      await pump(tester, [
        for (var i = 0; i < 3; i++)
          _tx(TransactionType.expense, 1000, DateTime(2026, 11, 2),
              categoryId: 'e$i', categoryName: 'Belanja $i'),
        _tx(TransactionType.income, 5000, DateTime(2026, 11, 2),
            categoryId: 'g', categoryName: 'Gaji'),
      ]);
      expect(find.text('Pengeluaran per Kategori'), findsOneWidget);
      expect(find.text('Pemasukan per Kategori'), findsOneWidget);
      expect(percentLabels([1000, 1000, 1000]), unorderedEquals(['33,4%', '33,3%', '33,3%']));
      expect(find.text('33,4%'), findsOneWidget);
      expect(find.text('33,3%'), findsNWidgets(2));
      expect(find.text('100,0%'), findsOneWidget);
    });

    testWidgets('ketuk dua kali hanya menyusun satu PDF', (tester) async {
      final result = Completer<Uint8List>();
      var builds = 0;
      await pump(
        tester,
        [_tx(TransactionType.expense, 3000, DateTime(2026, 11, 2))],
        pdfBuilder: (data, {required includeDetails, required categorySwatches}) {
          builds++;
          return result.future;
        },
      );
      await tester.tap(find.text('Buat PDF'));
      await tester.tap(find.text('Buat PDF'));
      await tester.pump();
      expect(builds, 1);
      expect(find.text('Menyusun PDF...'), findsOneWidget);
      expect(pdfButton(tester).onPressed, isNull);

      result.completeError(StateError('gagal'));
      await tester.pumpAndSettle();
      expect(builds, 1);
    });

    testWidgets('PDF gagal disusun: ada pesan dan bisa dicoba lagi', (tester) async {
      await pump(
        tester,
        [_tx(TransactionType.expense, 3000, DateTime(2026, 11, 2))],
        pdfBuilder: (data, {required includeDetails, required categorySwatches}) async =>
            throw StateError('memori penuh'),
      );
      await tester.tap(find.text('Buat PDF'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('PDF gagal dibuat. Coba lagi.'), findsOneWidget);
      expect(find.byType(ReportPreviewScreen), findsNothing);
      expect(pdfButton(tester).onPressed, isNotNull);
    });

    testWidgets('gagal membagikan: ada pesan dan tombolnya hidup lagi', (tester) async {
      const channel = MethodChannel('net.nfet.printing');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'sharePdf') throw PlatformException(code: 'gagal');
        // Tanpa canRaster, pratinjau diganti keterangan dan dokumennya tidak digambar.
        return call.method == 'printingInfo' ? <String, dynamic>{} : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(MaterialApp(
        home: ReportPreviewScreen(bytes: Uint8List(0), fileName: 'laporan.pdf'),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Pratinjau tidak bisa ditampilkan'), findsOneWidget);
      await tester.tap(find.text('Bagikan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Laporan gagal dibagikan. Coba lagi.'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Bagikan')).onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('layar kecil, teks besar, dan nominal terbesar tetap muat', (tester) async {
      useSize(tester, const Size(360, 640));
      final transactions = [
        for (final month in [10, 11])
          for (final type in [TransactionType.income, TransactionType.expense])
            for (var i = 0; i < 4; i++)
              _tx(type, 999999999999 - i, DateTime(2026, month, 2 + i),
                  categoryId: 'c$i', categoryName: 'Kategori bernama sangat panjang sekali $i'),
      ];
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        for (final dark in [false, true]) {
          await pump(tester, transactions, textScale: scale, dark: dark);
          for (var i = 0; i < 12; i++) {
            await tester.drag(find.byType(ListView), const Offset(0, -300));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull, reason: 'skala $scale, gelap $dark');
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });
}
