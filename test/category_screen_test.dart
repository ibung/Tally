// Form & pengelolaan kategori dengan SQLite sungguhan (sqflite ffi).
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
import 'package:tally/features/categories/presentation/categories_screen.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_form_sheet.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/repositories/category_repository.dart';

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

/// Mengganti kategori bawaan dengan [names] (pengeluaran). [spent] = kategori yang punya transaksi.
Future<void> _seed(WidgetTester t, List<String> names, {Map<String, int> spent = const {}}) =>
    _db(t, (db) async {
      final now = DateTime.now();
      await db.delete('categories');
      final wallet = (await db.query('wallets')).first['id'];
      for (final (i, name) in names.indexed) {
        final iso = DateTime(2026, 1, i + 1).toIso8601String();
        await db.insert('categories', {
          'id': name, 'name': name, 'type': 'expense', 'icon': 'food', 'color': '#0A0A0A',
          'is_archived': 0, 'created_at': iso, 'updated_at': iso,
        });
      }
      for (final MapEntry(key: name, value: amount) in spent.entries) {
        await db.insert('transactions', {
          'id': 'tx-$name', 'type': 'expense', 'amount': amount, 'wallet_id': wallet,
          'category_id': name, 'occurred_at': now.toIso8601String(),
          'local_date': DateFormatter.toLocalDate(now), 'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        });
      }
    });

Future<List<Map<String, Object?>>> _rows(WidgetTester t, String table) =>
    _db(t, (db) => db.query(table));

Future<ProviderContainer> _open(
  WidgetTester t, {
  Size size = const Size(392, 1200),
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
    child: MaterialApp(theme: AppTheme.darkTheme, home: const CategoriesScreen()),
  ));
  await _settle(t);
  return ProviderScope.containerOf(t.element(find.byType(CategoriesScreen)));
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

/// Membuka menu kategori [name] dari tab Kelola.
Future<void> _openMenu(WidgetTester t, String name) async {
  if (find.text('Kategori Aktif').evaluate().isEmpty) await _tap(t, find.text('Kelola Kategori'));
  await _tap(t, find.text(name));
}

Finder _inForm(Finder f) => find.descendant(of: find.byType(CategoryFormSheet), matching: f);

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
        await t.runAsync(() => DatabaseHelper.instance.closeDatabase());
        await t.pump(const Duration(seconds: 11));
      }
    });

class _SlowInsert extends CategoryRepository {
  @override
  Future<int> insert(CategoryModel category) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return super.insert(category);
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
    _tmp = Directory.systemTemp.createTempSync('tally_category_');
    await databaseFactory.setDatabasesPath(_tmp.path);
  });

  tearDown(() {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Form', () {
    _test('ketuk simpan berkali-kali hanya membuat satu kategori', (t) async {
      await _seed(t, []);
      await _open(t, overrides: [categoryRepositoryProvider.overrideWithValue(_SlowInsert())]);
      await _tap(t, find.text('Kelola Kategori'));
      await _tap(t, find.text('Tambah'));
      await t.enterText(find.byType(TextFormField), 'Kopi');
      await t.pump();
      final save = t.getCenter(find.text('Buat Kategori'));
      await t.tapAt(save);
      await t.tapAt(save);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 40));
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        if (find.byType(CategoryFormSheet).evaluate().isNotEmpty) await t.tapAt(save);
      }
      await _settle(t);
      expect(find.byType(CategoryFormSheet), findsNothing);
      expect(find.byType(CategoriesScreen), findsOneWidget);
      expect((await _rows(t, 'categories')).map((r) => r['name']), ['Kopi']);
    });

    _test('nama kembar: alasannya tampil di dalam lembar dan hilang saat namanya diubah', (t) async {
      await _seed(t, ['Kopi']);
      await _open(t);
      await _tap(t, find.text('Kelola Kategori'));
      await _tap(t, find.text('Tambah'));
      await t.enterText(find.byType(TextFormField), ' kopi');
      await _tap(t, find.text('Buat Kategori'));
      final message = _inForm(find.text('Kategori "Kopi" sudah ada.'));
      expect(message, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await t.enterText(find.byType(TextFormField), 'Kopi susu');
      await _settle(t, 2);
      expect(message, findsNothing);
      await _tap(t, find.text('Buat Kategori'));
      expect(find.byType(CategoryFormSheet), findsNothing);
      expect((await _rows(t, 'categories')).length, 2);
    });

    _test('jenis kategori yang sudah dipakai: alasannya tampil di dalam lembar', (t) async {
      await _seed(t, ['Kopi'], spent: {'Kopi': 18000});
      await _open(t);
      await _openMenu(t, 'Kopi');
      await _tap(t, find.text('Edit Kategori'));
      await _tap(t, _inForm(find.text('Pemasukan')));
      await _tap(t, find.text('Simpan Perubahan'));
      expect(
        _inForm(find.text('Jenis kategori yang sudah dipakai transaksi tidak bisa diubah.')),
        findsOneWidget,
      );
      expect((await _rows(t, 'categories')).single['type'], 'expense');
    });

    _test('mengganti ikon tidak mengubah warna kategori mana pun', (t) async {
      await _seed(t, ['Kopi', 'Kos', 'Laundry']);
      final c = await _open(t);
      final before = c.read(categorySwatchesProvider);
      await _openMenu(t, 'Kopi');
      await _tap(t, find.text('Edit Kategori'));
      await _tap(t, _inForm(find.byIcon(Icons.home_outlined)));
      await _tap(t, find.text('Simpan Perubahan'));
      final row = (await _rows(t, 'categories')).firstWhere((r) => r['id'] == 'Kopi');
      expect(row['icon'], 'home');
      expect(c.read(categorySwatchesProvider), before);
    });

    _test('kategori baru memakai warna yang tampil di form', (t) async {
      await _seed(t, ['Kopi']);
      final c = await _open(t);
      await _tap(t, find.text('Kelola Kategori'));
      await _tap(t, find.text('Tambah'));
      // Warna khas ikon makanan sudah dipakai Kopi, jadi yang tampil adalah warna penggantinya.
      await _tap(t, _inForm(find.byIcon(Icons.restaurant_outlined)));
      final shown = t.widget<Icon>(_inForm(find.byIcon(Icons.restaurant_outlined)).first).color;
      await t.enterText(find.byType(TextFormField), 'Jajan');
      await _tap(t, find.text('Buat Kategori'));
      final id = (await _rows(t, 'categories')).firstWhere((r) => r['name'] == 'Jajan')['id'];
      final swatches = c.read(categorySwatchesProvider);
      expect(swatches[id]!.dark, shown);
      expect(swatches[id], isNot(swatches['Kopi']));
    });
  });

  group('Kelola', () {
    _test('hapus: transaksinya tetap ada dan masuk "Tanpa Kategori", sesuai pesannya', (t) async {
      await _seed(t, ['Kopi'], spent: {'Kopi': 18000});
      await _open(t);
      await _openMenu(t, 'Kopi');
      await _tap(t, find.text('Hapus Kategori'));
      final text = _dialogText(t);
      expect(text, contains('tetap ada'));
      expect(text, contains('"Tanpa Kategori"'));
      await _tap(t, find.widgetWithText(ElevatedButton, 'Hapus'));
      expect(await _rows(t, 'categories'), isEmpty);
      final tx = (await _rows(t, 'transactions')).single;
      expect([tx['amount'], tx['category_id']], [18000, null]);
      await _tap(t, find.text('Grafik Analisis'));
      expect(find.text('Tanpa Kategori'), findsOneWidget);
      expect(find.text('Rp 18.000'), findsNWidgets(2), reason: 'total dan barisnya');
    });

    _test('arsip: pindah ke Diarsipkan, transaksinya tetap di grafik, lalu bisa dipulihkan', (t) async {
      await _seed(t, ['Kopi', 'Kos'], spent: {'Kopi': 18000});
      await _open(t);
      await _openMenu(t, 'Kopi');
      await _tap(t, find.text('Arsipkan Kategori'));
      expect(_dialogText(t), contains('tetap dihitung di grafik'));
      await _tap(t, find.widgetWithText(ElevatedButton, 'Arsipkan'));
      expect(find.text('Kopi'), findsNothing);
      expect(find.text('Kos'), findsOneWidget);

      await _tap(t, find.text('Diarsipkan'));
      expect(find.text('Kopi'), findsOneWidget);
      expect(find.text('Diarsipkan'), findsNWidgets(2), reason: 'pilihan dan label barisnya');

      await _tap(t, find.text('Grafik Analisis'));
      expect(find.text('Kopi'), findsOneWidget);
      expect(find.text('100,0%'), findsOneWidget);

      await _tap(t, find.text('Kelola Kategori'));
      await _tap(t, find.text('Kopi'));
      await _tap(t, find.text('Pulihkan Kategori'));
      expect(find.text('Tidak ada kategori di arsip'), findsOneWidget);
      expect((await _rows(t, 'categories')).map((r) => r['is_archived']), [0, 0]);
    });

    _test('membatalkan konfirmasi tidak mengubah apa pun', (t) async {
      await _seed(t, ['Kopi']);
      await _open(t);
      for (final action in ['Arsipkan Kategori', 'Hapus Kategori']) {
        await _openMenu(t, 'Kopi');
        await _tap(t, find.text(action));
        await _tap(t, find.text('Batal'));
      }
      expect((await _rows(t, 'categories')).single['is_archived'], 0);
    });
  });

  // Overflow apa pun menggagalkan tes. Font uji lebih lebar daripada font aslinya.
  for (final scale in [1.0, 1.5]) {
    _test('360x640, teks $scale: grafik, menu, form, dan konfirmasi muat', (t) async {
      const long = 'Langganan aplikasi dan hiburan keluarga besar';
      await _seed(t, [long, 'Kopi'], spent: {long: 999999999999, 'Kopi': 1});
      await _open(t, size: const Size(360, 640), scale: scale);
      expect(find.text('<0,1%'), findsOneWidget);
      await _tap(t, find.text(long));
      await _tap(t, find.byTooltip('Lihat grafik batang'));
      await _tap(t, find.text(long));
      await _tap(t, find.text('Pemasukan'));
      expect(find.text('Belum ada pemasukan'), findsOneWidget);
      await _openMenu(t, long);
      await _tap(t, find.text('Edit Kategori'));
      await t.enterText(find.byType(TextFormField), 'Kopi');
      await _tap(t, find.text('Simpan Perubahan'));
      expect(_inForm(find.text('Kategori "Kopi" sudah ada.')), findsOneWidget);
      await _tap(t, find.byTooltip('Tutup'));
      await _openMenu(t, long);
      await _tap(t, find.text('Hapus Kategori'));
      expect(find.widgetWithText(ElevatedButton, 'Hapus').hitTestable(), findsOneWidget);
      await _tap(t, find.text('Batal'));
    });
  }
}
