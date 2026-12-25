import 'dart:io';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'database_merge.dart';

class DatabaseHelper {
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  static Future<Database>? _opening;
  static const _uuid = Uuid();

  static const _dbName = 'tally.db';

  /// Sengaja tetap 3 di v2: tabel dan trigger sinkron dibuat di [_createSyncTables] tanpa
  /// mengubah tabel lama, supaya HP yang masih memakai v1 tetap bisa membaca cadangannya.
  static const _dbVersion = 3;

  /// Satu proses buka dipakai bersama oleh semua pemanggil yang datang bersamaan.
  Future<Database> get database {
    final current = _opening;
    if (current != null) return current;

    final opening = _initDatabase();
    _opening = opening;
    // Gagal dibuka (mis. penyimpanan penuh): panggilan berikutnya mencoba lagi dari awal.
    opening.then((_) {}, onError: (_) {
      if (identical(_opening, opening)) _opening = null;
    });
    return opening;
  }

  Future<String> getDatabaseFilePath() async {
    final dbPath = await getDatabasesPath();
    return join(dbPath, _dbName);
  }

  Future<void> closeDatabase() async {
    final opening = _opening;
    _opening = null;
    if (opening == null) return;
    try {
      await (await opening).close();
    } catch (_) {}
  }

  Future<int> getTransactionCount() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COUNT(*) as cnt FROM transactions');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// True jika pengguna belum mengisi apa pun: hanya ada dompet dan kategori bawaan yang
  /// belum pernah disentuh. Hanya dalam keadaan ini isi database boleh diganti isi cloud.
  Future<bool> isPristine([DatabaseExecutor? executor]) async {
    final db = executor ?? await database;
    final rows = await db.rawQuery('''
      SELECT
        (SELECT COUNT(*) FROM transactions) + (SELECT COUNT(*) FROM daily_budgets)
          + (SELECT COUNT(*) FROM deleted_records) AS filled,
        (SELECT COUNT(*) FROM wallets) AS wallets,
        (SELECT COUNT(*) FROM wallets
          WHERE name = 'Tunai' AND opening_balance = 0 AND created_at = updated_at) AS seed_wallets,
        (SELECT COUNT(*) FROM categories) AS categories,
        (SELECT COUNT(*) FROM categories
          WHERE created_at = updated_at AND created_at = (SELECT MIN(created_at) FROM wallets)) AS seed_categories
    ''');
    final r = rows.first;
    return r['filled'] == 0 &&
        r['wallets'] == 1 &&
        r['seed_wallets'] == 1 &&
        r['categories'] == _seedCategories.length &&
        r['seed_categories'] == _seedCategories.length;
  }

  /// Memasukkan isi file cadangan ke database lokal dalam satu transaksi: berhasil semua atau
  /// tidak berubah sama sekali. File database lokal tidak pernah ditimpa.
  ///
  /// [replace] membuang data lokal lebih dulu (tombol "Pulihkan"). Tanpa itu isinya digabung.
  Future<MergeResult> importBackup(String path, {bool replace = false}) async {
    final contents = await BackupContents.read(path);
    final db = await database;
    return db.transaction((txn) async {
      final wipe = replace || await isPristine(txn);
      if (wipe) {
        for (final table in kDataTables.reversed) {
          await txn.delete(table);
        }
        await txn.delete('deleted_records');
      }
      final result = await mergeBackup(txn, contents, dedupe: !replace);
      return wipe
          ? MergeResult(localChanged: true, remoteBehind: result.remoteBehind, changeSeq: result.changeSeq)
          : result;
    });
  }

  /// Salinan utuh file database untuk diunggah, beserta nomor perubahan yang tercakup di dalamnya.
  /// Dibaca di dalam transaksi eksklusif supaya tidak ada tulisan yang masuk di tengah jalan.
  Future<({List<int> bytes, int changeSeq})> snapshot() async {
    final db = await database;
    final wal = File('${db.path}-wal');
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {
        // Tidak dalam mode WAL.
      }
      final copy = await db.transaction((txn) async {
        // Tulisan yang masih di WAL belum ada di file utama: ulangi checkpoint.
        if (await wal.exists() && await wal.length() > 0) return null;
        return (bytes: await File(db.path).readAsBytes() as List<int>, changeSeq: await readChangeSeq(txn));
      }, exclusive: true);
      if (copy != null) return copy;
    }
    throw StateError('Database sedang sibuk, salinan tidak bisa dibuat.');
  }

  Future<int> getChangeSeq() async => readChangeSeq(await database);

  /// Status sinkron disimpan di database yang sama dengan datanya, jadi keduanya selalu cocok
  /// walau aplikasi mati mendadak atau dipulihkan dari cadangan Android.
  Future<Map<String, String>> readSyncState() async {
    final rows = await (await database).query('sync_state', where: "key != 'change_seq'");
    return {for (final r in rows) r['key'] as String: '${r['value']}'};
  }

  /// Nilai null menghapus kuncinya.
  Future<void> writeSyncState(Map<String, String?> values) async {
    final batch = (await database).batch();
    for (final MapEntry(:key, :value) in values.entries) {
      if (value == null) {
        batch.delete('sync_state', where: 'key = ?', whereArgs: [key]);
      } else {
        batch.insert('sync_state', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<Database> _initDatabase() async {
    return await openDatabase(
      await getDatabaseFilePath(),
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await _createSyncTables(db);

        // Bersihkan transaksi orphan dari wallet yang sudah tidak ada
        await db.execute('''
          DELETE FROM transactions 
          WHERE wallet_id IS NOT NULL 
            AND wallet_id NOT IN (SELECT id FROM wallets)
            AND source_wallet_id IS NULL
        ''');

        // Pastikan kolom period ada di tabel daily_budgets
        final columns = await db.rawQuery('PRAGMA table_info(daily_budgets)');
        final hasPeriod = columns.any((c) => c['name'] == 'period');
        if (!hasPeriod) {
          await db.execute("ALTER TABLE daily_budgets ADD COLUMN period TEXT NOT NULL DEFAULT 'daily'");
        }

        await normalizeLegacyRows(db);
      },
    );
  }

  /// Trigger mencatat setiap penghapusan dan menaikkan nomor perubahan, dari jalur mana pun
  /// data ditulis. Dibuat setelah data bawaan diisi, jadi data bawaan tidak terhitung perubahan.
  static Future<void> _createSyncTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS deleted_records (
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        deleted_at TEXT NOT NULL,
        replaced_by TEXT,
        PRIMARY KEY (table_name, record_id)
      )
    ''');
    await db.execute('CREATE TABLE IF NOT EXISTS sync_state (key TEXT PRIMARY KEY, value)');
    await db.execute("INSERT OR IGNORE INTO sync_state (key, value) VALUES ('change_seq', 0)");

    const bump = "UPDATE sync_state SET value = value + 1 WHERE key = 'change_seq';";
    for (final table in kDataTables) {
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_inserted AFTER INSERT ON $table BEGIN
          DELETE FROM deleted_records WHERE table_name = '$table' AND record_id = NEW.id;
          $bump
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_updated AFTER UPDATE ON $table BEGIN
          $bump
        END
      ''');
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_deleted AFTER DELETE ON $table BEGIN
          INSERT OR IGNORE INTO deleted_records (table_name, record_id, deleted_at)
            VALUES ('$table', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
          $bump
        END
      ''');
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. Wallets table (PRD Bab 8)
    await db.execute('''
      CREATE TABLE wallets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'cash',
        opening_balance INTEGER NOT NULL DEFAULT 0,
        color TEXT,
        icon TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 2. Categories table (PRD Bab 8)
    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK(type IN ('income', 'expense')),
        icon TEXT,
        color TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 3. Daily Budgets / Kuota (Harian, Mingguan, Bulanan)
    await db.execute('''
      CREATE TABLE daily_budgets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        daily_limit INTEGER NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT,
        period TEXT NOT NULL DEFAULT 'daily',
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 4. Transactions table (PRD Bab 8)
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL CHECK(type IN ('income', 'expense', 'transfer')),
        amount INTEGER NOT NULL,
        category_id TEXT,
        wallet_id TEXT,
        source_wallet_id TEXT,
        destination_wallet_id TEXT,
        budget_id TEXT,
        occurred_at TEXT NOT NULL,
        local_date TEXT NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
        FOREIGN KEY (source_wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
        FOREIGN KEY (destination_wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
        FOREIGN KEY (budget_id) REFERENCES daily_budgets(id) ON DELETE SET NULL
      )
    ''');

    // Indexing for rapid queries
    await _createIndexes(db);

    // Seed default categories and default wallet
    await _seedDefaultData(db);
  }

  Future<void> _createIndexes(Database db) async {
    const indexes = {
      'idx_tx_local_date': 'local_date',
      'idx_tx_wallet_id': 'wallet_id',
      'idx_tx_budget_id': 'budget_id',
      'idx_tx_occurred_at': 'occurred_at',
      'idx_tx_category_id': 'category_id',
      'idx_tx_source_wallet_id': 'source_wallet_id',
      'idx_tx_destination_wallet_id': 'destination_wallet_id',
    };
    for (final e in indexes.entries) {
      await db.execute('CREATE INDEX IF NOT EXISTS ${e.key} ON transactions(${e.value})');
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Hapus tabel lama dari versi uji coba awal untuk migrasi ke skema PRD
      await db.execute('DROP TABLE IF EXISTS transactions');
      await db.execute('DROP TABLE IF EXISTS budgets');
      await db.execute('DROP TABLE IF EXISTS daily_budgets');
      await db.execute('DROP TABLE IF EXISTS categories');
      await db.execute('DROP TABLE IF EXISTS wallets');

      // Buat ulang tabel dengan skema baru dan seed data
      await _onCreate(db, newVersion);
      return;
    }
    if (oldVersion < 3) {
      await _createIndexes(db);
    }
  }

  static const _seedCategories = [
    // Expense categories
    {'name': 'Makanan & Minuman', 'icon': 'food', 'type': 'expense'},
    {'name': 'Transportasi', 'icon': 'transport', 'type': 'expense'},
    {'name': 'Belanja', 'icon': 'shopping', 'type': 'expense'},
    {'name': 'Tagihan & Utilitas', 'icon': 'bill', 'type': 'expense'},
    {'name': 'Hiburan', 'icon': 'entertainment', 'type': 'expense'},
    {'name': 'Kesehatan', 'icon': 'health', 'type': 'expense'},
    {'name': 'Pendidikan', 'icon': 'education', 'type': 'expense'},
    {'name': 'Lainnya', 'icon': 'other', 'type': 'expense'},
    // Income categories
    {'name': 'Gaji', 'icon': 'salary', 'type': 'income'},
    {'name': 'Freelance', 'icon': 'freelance', 'type': 'income'},
    {'name': 'Investasi', 'icon': 'investment', 'type': 'income'},
    {'name': 'Bonus / Hadiah', 'icon': 'gift', 'type': 'income'},
    {'name': 'Lainnya', 'icon': 'other', 'type': 'income'},
  ];

  Future<void> _seedDefaultData(Database db) async {
    final now = DateTime.now().toUtc().toIso8601String();

    // Default Wallet: Tunai
    await db.insert('wallets', {
      'id': _uuid.v4(),
      'name': 'Tunai',
      'type': 'cash',
      'opening_balance': 0,
      'color': '#0A0A0A',
      'icon': 'wallet',
      'is_archived': 0,
      'created_at': now,
      'updated_at': now,
    });

    for (final cat in _seedCategories) {
      await db.insert('categories', {
        'id': _uuid.v4(),
        'name': cat['name']!,
        'type': cat['type']!,
        'icon': cat['icon']!,
        'color': '#0A0A0A',
        'is_archived': 0,
        'created_at': now,
        'updated_at': now,
      });
    }
  }
}
