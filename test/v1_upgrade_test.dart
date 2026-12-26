import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

/// Memasang v2 di atas v1.0.0 tidak boleh menghilangkan atau mengubah catatan keuangan.
/// Skema di bawah disalin apa adanya dari v1.0.0 dan tidak ikut berubah bersama aplikasi.
const _v1Schema = [
  '''CREATE TABLE wallets (id TEXT PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL DEFAULT 'cash',
      opening_balance INTEGER NOT NULL DEFAULT 0, color TEXT, icon TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
  '''CREATE TABLE categories (id TEXT PRIMARY KEY, name TEXT NOT NULL,
      type TEXT NOT NULL CHECK(type IN ('income', 'expense')), icon TEXT, color TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
  '''CREATE TABLE daily_budgets (id TEXT PRIMARY KEY, name TEXT NOT NULL, daily_limit INTEGER NOT NULL,
      start_date TEXT NOT NULL, end_date TEXT, period TEXT NOT NULL DEFAULT 'daily',
      is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
  '''CREATE TABLE transactions (id TEXT PRIMARY KEY,
      type TEXT NOT NULL CHECK(type IN ('income', 'expense', 'transfer')), amount INTEGER NOT NULL,
      category_id TEXT, wallet_id TEXT, source_wallet_id TEXT, destination_wallet_id TEXT, budget_id TEXT,
      occurred_at TEXT NOT NULL, local_date TEXT NOT NULL, note TEXT,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
      FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL,
      FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
      FOREIGN KEY (source_wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
      FOREIGN KEY (destination_wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
      FOREIGN KEY (budget_id) REFERENCES daily_budgets(id) ON DELETE SET NULL)''',
  'CREATE INDEX idx_tx_local_date ON transactions(local_date)',
];

const _v1Balance = '''
  SELECT w.id, w.opening_balance
    + COALESCE((SELECT SUM(amount) FROM transactions WHERE wallet_id = w.id AND type = 'income'), 0)
    - COALESCE((SELECT SUM(amount) FROM transactions WHERE wallet_id = w.id AND type = 'expense'), 0)
    + COALESCE((SELECT SUM(amount) FROM transactions WHERE destination_wallet_id = w.id AND type = 'transfer'), 0)
    - COALESCE((SELECT SUM(amount) FROM transactions WHERE source_wallet_id = w.id AND type = 'transfer'), 0)
    AS balance
  FROM wallets w''';

void main() {
  late Directory tmp;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('tally_v1_');
    await databaseFactory.setDatabasesPath(tmp.path);
  });

  tearDown(() async {
    await DatabaseHelper.instance.closeDatabase();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('semua catatan, saldo, dan kuota v1 utuh setelah dibuka v2', () async {
    final random = Random(7);
    const wallets = ['tunai', 'bca', 'gopay', 'lama'];
    final v1 = await databaseFactory.openDatabase(p.join(tmp.path, 'tally.db'),
        options: OpenDatabaseOptions(
          version: 3,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, _) async {
            for (final sql in _v1Schema) {
              await db.execute(sql);
            }
          },
        ));

    const at = '2026-10-01T08:00:00.000';
    for (final (i, id) in wallets.indexed) {
      await v1.insert('wallets', {
        'id': id, 'name': id, 'opening_balance': i * 150000, 'is_archived': id == 'lama' ? 1 : 0,
        'created_at': at, 'updated_at': at,
      });
    }
    for (final (id, type) in [('makan', 'expense'), ('transport', 'expense'), ('gaji', 'income')]) {
      await v1.insert('categories', {'id': id, 'name': id, 'type': type, 'created_at': at, 'updated_at': at});
    }
    for (final (id, period, end) in [('harian', 'daily', null), ('bulanan', 'monthly', '2026-10-31')]) {
      await v1.insert('daily_budgets', {
        'id': id, 'name': id, 'daily_limit': 50000, 'start_date': '2026-10-01', 'end_date': end,
        'period': period, 'created_at': at, 'updated_at': at,
      });
    }
    for (var i = 0; i < 231; i++) {
      final when = DateTime(2026, 10, 1, 7).add(Duration(hours: i * 8, minutes: i));
      final type = ['expense', 'expense', 'expense', 'income', 'transfer'][random.nextInt(5)];
      final from = random.nextInt(4), to = (from + 1 + random.nextInt(3)) % 4;
      final transfer = type == 'transfer';
      await v1.insert('transactions', {
        'id': 'tx$i', 'type': type, 'amount': 1000 + random.nextInt(200000),
        'category_id': transfer ? null : (type == 'income' ? 'gaji' : 'makan'),
        // v1 membiarkan dompet lama tertinggal saat jenis transaksi diubah menjadi transfer
        'wallet_id': transfer && i.isOdd ? null : wallets[from],
        'source_wallet_id': transfer ? wallets[from] : null,
        'destination_wallet_id': transfer ? wallets[to] : null,
        'budget_id': type == 'expense' && i % 3 == 0 ? 'harian' : null,
        'occurred_at': when.toIso8601String(),
        'local_date': when.toIso8601String().substring(0, 10),
        'note': i % 4 == 0 ? null : 'catatan $i',
        'created_at': when.toIso8601String(), 'updated_at': when.toIso8601String(),
      });
    }

    const kept = ['id', 'type', 'amount', 'occurred_at', 'local_date', 'note', 'created_at', 'updated_at'];
    final before = await v1.query('transactions', columns: kept, orderBy: 'id');
    final balances = {for (final r in await v1.rawQuery(_v1Balance)) r['id']: r['balance']};
    await v1.close();

    final v2 = await DatabaseHelper.instance.database;
    expect(await v2.query('transactions', columns: kept, orderBy: 'id'), before);
    final after = await WalletRepository().getAll(includeArchived: true);
    expect({for (final w in after) w.id: w.currentBalance}, balances);
    expect(after.singleWhere((w) => w.id == 'lama').isArchived, isTrue);
    expect(await TransactionRepository().getAll(), hasLength(231));
    expect((await BudgetRepository().getAll(includeInactive: true)).map((b) => b.id), unorderedEquals(['harian', 'bulanan']));

    // Data lama dianggap belum tersinkron, bukan ponsel kosong yang boleh ditimpa isi cloud.
    expect(await DatabaseHelper.instance.isPristine(), isFalse);
    expect(await v2.query('deleted_records'), isEmpty);
  });
}
