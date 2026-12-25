import 'package:sqflite/sqflite.dart';

/// Tabel data pengguna, induk lebih dulu agar foreign key selalu terpenuhi.
const kDataTables = ['wallets', 'categories', 'daily_budgets', 'transactions'];
const _parentTables = ['wallets', 'categories', 'daily_budgets'];

/// Kolom transaksi yang menunjuk ke tabel induk.
const _references = {
  'category_id': 'categories',
  'budget_id': 'daily_budgets',
  'wallet_id': 'wallets',
  'source_wallet_id': 'wallets',
  'destination_wallet_id': 'wallets',
};
const _walletColumns = ['wallet_id', 'source_wallet_id', 'destination_wallet_id'];

/// Catatan penghapusan yang lebih tua dari ini dibuang.
const _tombstoneRetention = Duration(days: 365);

typedef BackupRow = Map<String, Object?>;
typedef RecordKey = (String table, String id);

/// File cadangan tidak bisa dibaca sebagai database Tally.
class BackupUnreadableException implements Exception {
  const BackupUnreadableException(this.reason);
  final String reason;

  @override
  String toString() => 'BackupUnreadableException: $reason';
}

/// Penanda bahwa sebuah baris sudah dihapus, supaya HP lain tidak memunculkannya lagi.
/// [replacedBy] terisi jika baris itu dilebur ke baris lain (duplikat).
class Tombstone {
  const Tombstone(this.deletedAt, {this.replacedBy});
  final DateTime deletedAt;
  final String? replacedBy;

  int get _ms => deletedAt.millisecondsSinceEpoch;
}

/// Isi satu file cadangan, sudah divalidasi dan dimuat ke memori.
class BackupContents {
  const BackupContents(this.rows, this.tombstones);

  final Map<String, Map<String, BackupRow>> rows;
  final Map<RecordKey, Tombstone> tombstones;

  /// Membaca salinan file cadangan di [path]. File lama tanpa tabel penghapusan tetap didukung.
  static Future<BackupContents> read(String path) async {
    Database? db;
    try {
      db = await openDatabase(path, singleInstance: false);
      final check = await db.rawQuery('PRAGMA integrity_check(1)');
      final verdict = check.isEmpty ? null : check.first.values.first;
      if (verdict != 'ok') throw BackupUnreadableException('$verdict');

      final tables = {
        for (final r in await db.query('sqlite_master', columns: ['name'], where: "type = 'table'"))
          r['name'] as String,
      };
      final missing = kDataTables.where((t) => !tables.contains(t));
      if (missing.isNotEmpty) {
        throw BackupUnreadableException('tabel ${missing.join(', ')} tidak ada');
      }

      return BackupContents(
        {for (final t in kDataTables) t: _byId(await db.query(t))},
        tables.contains('deleted_records') ? await _readTombstones(db) : {},
      );
    } on DatabaseException catch (e) {
      throw BackupUnreadableException('$e');
    } finally {
      try {
        await db?.close();
      } catch (_) {}
    }
  }
}

class MergeResult {
  const MergeResult({
    required this.localChanged,
    required this.remoteBehind,
    required this.changeSeq,
  });

  /// Ada baris lokal yang berubah, layar perlu dimuat ulang.
  final bool localChanged;

  /// Data lokal memuat sesuatu yang belum ada di cadangan itu.
  final bool remoteBehind;

  /// Nomor perubahan lokal tepat setelah penggabungan.
  final int changeSeq;
}

/// Menggabungkan [remote] ke database lokal di dalam satu transaksi.
///
/// Untuk tiap baris, versi dengan `updated_at` terbaru yang menang. Penghapusan menang atas
/// versi yang tidak lebih baru dari waktu hapusnya. Hasilnya sama di HP mana pun digabung.
Future<MergeResult> mergeBackup(Transaction txn, BackupContents remote, {bool dedupe = true}) async {
  final local = {for (final t in kDataTables) t: _byId(await txn.query(t))};
  final columns = {for (final t in kDataTables) t: await _columnsOf(txn, t)};
  final tombs = _unionTombstones(await _readTombstones(txn), remote.tombstones);
  var changed = false;

  BackupRow? newest(String table, String id) {
    final l = local[table]![id], r = remote.rows[table]![id];
    if (l == null || r == null) return l ?? r;
    return _updatedMs(r) > _updatedMs(l) ? r : l;
  }

  Set<String> allIds(String table) => {...local[table]!.keys, ...remote.rows[table]!.keys};

  bool isDeleted(String table, String id) {
    final tomb = tombs[(table, id)];
    return tomb != null && _updatedMs(newest(table, id)!) <= tomb._ms;
  }

  final liveTx = <String, BackupRow>{
    for (final id in allIds('transactions'))
      if (!isDeleted('transactions', id)) id: newest('transactions', id)!,
  };

  // Transaksi yang dicatat setelah dompetnya dihapus di HP lain menghidupkan dompet itu lagi,
  // karena uangnya memang masih dipakai.
  final revivedWallets = <String>{};
  for (final tx in liveTx.values) {
    for (final col in _walletColumns) {
      final id = tx[col] as String?;
      final tomb = id == null ? null : tombs[('wallets', id)];
      if (tomb != null && tomb.replacedBy == null && _updatedMs(tx) > tomb._ms) revivedWallets.add(id!);
    }
  }

  final alive = {
    for (final t in _parentTables)
      t: {
        for (final id in allIds(t))
          if (!isDeleted(t, id) || (t == 'wallets' && revivedWallets.contains(id))) id,
      },
  };

  /// Id induk yang masih hidup untuk [id], mengikuti rantai peleburan duplikat.
  String? resolve(String table, String? id) {
    final seen = <String>{};
    for (var cur = id; cur != null && seen.add(cur); cur = tombs[(table, cur)]?.replacedBy) {
      if (alive[table]!.contains(cur)) return cur;
    }
    return null;
  }

  Future<void> write(String table, String id, BackupRow row) async {
    final values = {
      for (final e in row.entries)
        if (columns[table]!.contains(e.key)) e.key: e.value,
    };
    if (local[table]!.containsKey(id)) {
      await txn.update(table, values, where: 'id = ?', whereArgs: [id]);
    } else {
      await txn.insert(table, values);
    }
    changed = true;
  }

  for (final table in _parentTables) {
    for (final id in alive[table]!) {
      final row = newest(table, id)!;
      if (!identical(row, local[table]![id])) await write(table, id, row);
      tombs.remove((table, id));
    }
  }

  for (final MapEntry(key: id, value: tx) in liveTx.entries) {
    final refs = {for (final e in _references.entries) e.key: resolve(e.value, tx[e.key] as String?)};

    // Transaksi ikut terhapus bersama dompetnya. Transfer tetap ada selama satu sisinya masih
    // ada, supaya saldo dompet itu tidak berubah.
    final hadWallet = _walletColumns.any((c) => tx[c] != null);
    final hasWallet = _walletColumns.any((c) => refs[c] != null);
    if (hadWallet && !hasWallet) {
      final wallet = _walletColumns.map((c) => tx[c] as String?).firstWhere((w) => w != null)!;
      final deletedAt = tombs[('wallets', wallet)]?.deletedAt ?? DateTime.now();
      tombs[('transactions', id)] = Tombstone(_notBefore(deletedAt, tx));
      continue;
    }

    tombs.remove(('transactions', id));
    if (!identical(tx, local['transactions']![id])) {
      await write('transactions', id, {...tx, ...refs});
    } else if (refs.entries.any((e) => tx[e.key] != e.value)) {
      await txn.update('transactions', refs, where: 'id = ?', whereArgs: [id]);
      changed = true;
    }
  }

  for (final table in kDataTables.reversed) {
    for (final id in local[table]!.keys) {
      if (tombs.containsKey((table, id))) {
        await txn.delete(table, where: 'id = ?', whereArgs: [id]);
        changed = true;
      }
    }
  }

  if (dedupe) changed = await _mergeDuplicates(txn, tombs) || changed;
  await normalizeLegacyRows(txn);

  final cutoff = DateTime.now().subtract(_tombstoneRetention);
  tombs.removeWhere((_, t) => t.deletedAt.isBefore(cutoff));
  await txn.delete('deleted_records');
  final batch = txn.batch();
  for (final MapEntry(key: (table, id), value: t) in tombs.entries) {
    batch.insert('deleted_records', {
      'table_name': table,
      'record_id': id,
      'deleted_at': t.deletedAt.toUtc().toIso8601String(),
      'replaced_by': t.replacedBy,
    });
  }
  await batch.commit(noResult: true);

  return MergeResult(
    localChanged: changed,
    remoteBehind: await _isRemoteBehind(txn, remote, tombs),
    changeSeq: await readChangeSeq(txn),
  );
}

/// Nomor yang naik setiap ada baris data yang ditulis atau dihapus (lewat trigger).
Future<int> readChangeSeq(DatabaseExecutor db) async =>
    Sqflite.firstIntValue(await db.rawQuery("SELECT value FROM sync_state WHERE key = 'change_seq'")) ?? 0;

/// Merapikan baris yang ditulis versi lama aplikasi.
///
/// `updated_at` sengaja tidak diubah: ini bukan editan pengguna, jadi tidak boleh mengalahkan
/// editan dari HP lain. Hasilnya sama di setiap HP.
Future<void> normalizeLegacyRows(DatabaseExecutor db) async {
  await _clearStaleReferences(db);
  await _convertLegacyBudgetPeriods(db);
}

/// Versi lama tidak mengosongkan dompet, kategori, dan kuota lama saat jenis transaksi diubah,
/// misalnya dari pengeluaran menjadi transfer.
Future<void> _clearStaleReferences(DatabaseExecutor db) => db.execute('''
      UPDATE transactions SET
        budget_id = CASE WHEN type = 'expense' THEN budget_id END,
        category_id = CASE WHEN type <> 'transfer' THEN category_id END,
        wallet_id = CASE WHEN type <> 'transfer' THEN wallet_id END,
        source_wallet_id = CASE WHEN type = 'transfer' THEN source_wallet_id END,
        destination_wallet_id = CASE WHEN type = 'transfer' THEN destination_wallet_id END
      WHERE (type <> 'expense' AND budget_id IS NOT NULL)
        OR (type = 'transfer' AND COALESCE(category_id, wallet_id) IS NOT NULL)
        OR (type <> 'transfer' AND COALESCE(source_wallet_id, destination_wallet_id) IS NOT NULL)
    ''');

/// Periode kuota 'weekly' & 'custom' (Bebas) sudah dihapus dari aplikasi.
/// Kuota lama dikonversi menjadi harian: limit dibagi durasi siklus (mingguan 7 hari,
/// bebas = rentang tanggalnya), dibulatkan ke atas per Rp 1.000.
Future<void> _convertLegacyBudgetPeriods(DatabaseExecutor db) async {
  final rows = await db.query(
    'daily_budgets',
    columns: ['id', 'daily_limit', 'start_date', 'end_date', 'period'],
    where: "period IN ('weekly', 'custom')",
  );
  for (final row in rows) {
    var days = 7;
    if (row['period'] == 'custom') {
      final start = DateTime.tryParse(row['start_date']?.toString() ?? '');
      final end = DateTime.tryParse(row['end_date']?.toString() ?? '');
      days = (start != null && end != null && !end.isBefore(start)) ? end.difference(start).inDays + 1 : 1;
    }
    final limit = (row['daily_limit'] as num?)?.toInt() ?? 0;
    final perDay = limit <= 0 ? 0 : ((limit + days * 1000 - 1) ~/ (days * 1000)) * 1000;

    await db.update(
      'daily_budgets',
      {'period': 'daily', 'daily_limit': perDay, 'end_date': null},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
  }
}

/// Dua HP yang dipasang terpisah sama-sama punya kategori dan dompet "Tunai" bawaan dengan id
/// berbeda. Setelah digabung, duplikatnya dilebur. Id terkecil yang dipertahankan supaya semua
/// HP memilih baris yang sama.
Future<bool> _mergeDuplicates(Transaction txn, Map<RecordKey, Tombstone> tombs) async {
  var changed = false;

  Future<void> drop(String table, List<String> refColumns, BackupRow row, String keepId) async {
    final id = row['id'] as String;
    for (final col in refColumns) {
      await txn.update('transactions', {col: keepId}, where: '$col = ?', whereArgs: [id]);
    }
    await txn.delete(table, where: 'id = ?', whereArgs: [id]);
    tombs[(table, id)] = Tombstone(_notBefore(DateTime.now(), row), replacedBy: keepId);
    changed = true;
  }

  final groups = <(Object?, String), List<BackupRow>>{};
  for (final c in await txn.query('categories', orderBy: 'id')) {
    groups.putIfAbsent((c['type'], (c['name'] as String).trim().toLowerCase()), () => []).add(c);
  }
  for (final group in groups.values.where((g) => g.length > 1)) {
    final keep = group.first;
    // Isi diambil dari versi yang pernah diedit, lalu yang terbaru.
    final best = group.reduce((a, b) {
      final ea = _isEdited(a), eb = _isEdited(b);
      if (ea != eb) return ea ? a : b;
      return _updatedMs(b) > _updatedMs(a) ? b : a;
    });
    if (_isEdited(best) && !identical(best, keep)) {
      await txn.update('categories', {...best, 'id': keep['id'], 'created_at': keep['created_at']},
          where: 'id = ?', whereArgs: [keep['id']]);
    }
    for (final row in group.skip(1)) {
      await drop('categories', ['category_id'], row, keep['id'] as String);
    }
  }

  // Dompet lain tidak pernah dilebur berdasarkan nama karena bisa mengubah saldo nyata.
  final cash = await txn.query('wallets',
      where: "type = 'cash' AND LOWER(TRIM(name)) = 'tunai'", orderBy: 'id');
  bool untouched(BackupRow w) => w['opening_balance'] == 0 && !_isEdited(w);
  if (cash.length > 1 && cash.any(untouched)) {
    final keep = cash.firstWhere((w) => !untouched(w), orElse: () => cash.first);
    for (final w in cash.where((w) => untouched(w) && w['id'] != keep['id'])) {
      await drop('wallets', _walletColumns, w, keep['id'] as String);
    }
  }
  return changed;
}

Future<bool> _isRemoteBehind(
  Transaction txn,
  BackupContents remote,
  Map<RecordKey, Tombstone> tombs,
) async {
  for (final table in kDataTables) {
    final remoteRows = remote.rows[table]!;
    for (final row in await txn.query(table, columns: ['id', 'updated_at'])) {
      final r = remoteRows[row['id']];
      if (r == null || _updatedMs(r) != _updatedMs(row)) return true;
    }
  }
  return tombs.entries.any((e) {
    final r = remote.tombstones[e.key];
    return r == null || r._ms < e.value._ms || r.replacedBy != e.value.replacedBy;
  });
}

Map<RecordKey, Tombstone> _unionTombstones(
  Map<RecordKey, Tombstone> a,
  Map<RecordKey, Tombstone> b,
) {
  final result = {...a};
  for (final MapEntry(:key, :value) in b.entries) {
    final current = result[key];
    if (current == null || value._ms > current._ms) {
      result[key] = value;
    }
  }
  return result;
}

Future<Map<RecordKey, Tombstone>> _readTombstones(DatabaseExecutor db) async {
  final result = <RecordKey, Tombstone>{};
  for (final r in await db.query('deleted_records')) {
    final deletedAt = DateTime.tryParse(r['deleted_at']?.toString() ?? '');
    if (deletedAt == null) continue;
    result[(r['table_name'] as String, r['record_id'] as String)] =
        Tombstone(deletedAt, replacedBy: r['replaced_by'] as String?);
  }
  return result;
}

Map<String, BackupRow> _byId(List<BackupRow> rows) => {
      for (final r in rows)
        if (r['id'] != null) r['id'] as String: r,
    };

Future<Set<String>> _columnsOf(DatabaseExecutor db, String table) async =>
    {for (final c in await db.rawQuery('PRAGMA table_info($table)')) c['name'] as String};

/// Dibandingkan per milidetik karena waktu hapus dari SQLite tidak menyimpan mikrodetik.
int _updatedMs(BackupRow row) => DateTime.tryParse(row['updated_at']?.toString() ?? '')?.millisecondsSinceEpoch ?? 0;

bool _isEdited(BackupRow row) => row['updated_at'] != row['created_at'];

/// Waktu hapus tidak boleh lebih tua dari versi baris yang dihapus, kalau tidak baris itu hidup lagi.
DateTime _notBefore(DateTime time, BackupRow row) {
  final updated = DateTime.fromMillisecondsSinceEpoch(_updatedMs(row));
  return time.isBefore(updated) ? updated : time;
}
