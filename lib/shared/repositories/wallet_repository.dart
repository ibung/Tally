import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/wallet_model.dart';

class WalletRepository {
  final DatabaseHelper _db;

  WalletRepository({DatabaseHelper? db})
      : _db = db ?? DatabaseHelper.instance;

  /// Ekspresi SQL saldo dompet (alias `w`) sampai tanggal di parameter pertama (?1).
  /// Transaksi bertanggal sesudahnya belum terjadi, jadi belum mengubah saldo.
  static final String _balanceSql = () {
    String sum(String col, String type) =>
        "COALESCE((SELECT SUM(amount) FROM transactions "
        "WHERE $col = w.id AND type = '$type' AND local_date <= ?1), 0)";
    return '(w.opening_balance + ${sum('wallet_id', 'income')} - ${sum('wallet_id', 'expense')}'
        " + ${sum('destination_wallet_id', 'transfer')} - ${sum('source_wallet_id', 'transfer')})";
  }();

  static String get _today => DateFormatter.toLocalDate(DateTime.now());

  Future<List<WalletModel>> getAll({bool includeArchived = false}) async {
    final database = await _db.database;
    final where = includeArchived ? '' : 'WHERE w.is_archived = 0';
    // Saldo dinamis tiap wallet (PRD Bab 7), satu query untuk semua wallet.
    final maps = await database.rawQuery(
      'SELECT w.*, $_balanceSql AS balance FROM wallets w $where ORDER BY w.name COLLATE NOCASE ASC',
      [_today],
    );
    return maps
        .map((m) => WalletModel.fromMap(m, calculatedBalance: (m['balance'] as num).toInt()))
        .toList();
  }

  Future<WalletModel?> getById(String id) async {
    final database = await _db.database;
    final maps = await database.rawQuery(
      'SELECT w.*, $_balanceSql AS balance FROM wallets w WHERE w.id = ?2',
      [_today, id],
    );
    if (maps.isEmpty) return null;
    return WalletModel.fromMap(maps.first, calculatedBalance: (maps.first['balance'] as num).toInt());
  }

  Future<int> insert(WalletModel wallet) async {
    final database = await _db.database;
    return database.insert('wallets', wallet.toMap());
  }

  Future<int> update(WalletModel wallet) async {
    final database = await _db.database;
    return database.update(
      'wallets',
      wallet.copyWith(updatedAt: DateTime.now()).toMap(),
      where: 'id = ?',
      whereArgs: [wallet.id],
    );
  }

  Future<int> archive(String id, {bool archived = true}) async {
    final database = await _db.database;
    return database.update(
      'wallets',
      {
        'is_archived': archived ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Transaksi yang hanya milik dompet ?1. Transfer dengan dompet lain tidak termasuk.
  static const _ownTransactions = '''
    (type <> 'transfer' AND wallet_id = ?1)
    OR (source_wallet_id = ?1 AND (destination_wallet_id IS NULL OR destination_wallet_id = ?1))
    OR (destination_wallet_id = ?1 AND source_wallet_id IS NULL)
  ''';

  /// Banyaknya transaksi yang ikut terhapus oleh [delete].
  Future<int> countOwnTransactions(String id) async {
    final database = await _db.database;
    final rows = await database.rawQuery(
      'SELECT COUNT(*) AS total FROM transactions WHERE $_ownTransactions',
      [id],
    );
    return (rows.first['total'] as num).toInt();
  }

  /// Menghapus dompet beserta pemasukan dan pengeluarannya.
  /// Transfer dengan dompet lain tetap ada (sisi dompet ini menjadi NULL lewat foreign key),
  /// supaya saldo dompet lain itu tidak ikut berubah.
  Future<int> delete(String id) async {
    final database = await _db.database;
    return database.transaction((txn) async {
      await txn.delete('transactions', where: _ownTransactions, whereArgs: [id]);
      return txn.delete('wallets', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Menghitung saldo wallet secara akurat sesuai PRD Bab 7:
  /// Saldo = saldo awal + pemasukan - pengeluaran + transfer masuk - transfer keluar
  /// Yang dihitung hanya transaksi sampai [upToLocalDate] (bawaan: hari ini).
  Future<int> getWalletBalance(String walletId, {String? upToLocalDate}) async {
    final database = await _db.database;
    final rows = await database.rawQuery(
      'SELECT $_balanceSql AS balance FROM wallets w WHERE w.id = ?2',
      [upToLocalDate ?? _today, walletId],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['balance'] as num).toInt();
  }
}
