import 'package:tally/core/database/database_helper.dart';
import 'package:tally/shared/models/wallet_model.dart';

class WalletRepository {
  final DatabaseHelper _db;

  WalletRepository({DatabaseHelper? db})
      : _db = db ?? DatabaseHelper.instance;

  /// Ekspresi SQL saldo wallet (alias `w`), dihitung dalam satu query.
  /// Tiap subquery memakai satu placeholder tanggal jika [withDate] true.
  static String _balanceSql({required bool withDate}) {
    final d = withDate ? ' AND local_date <= ?' : '';
    String sum(String col, String type) =>
        "COALESCE((SELECT SUM(amount) FROM transactions WHERE $col = w.id AND type = '$type'$d), 0)";
    return '(w.opening_balance + ${sum('wallet_id', 'income')} - ${sum('wallet_id', 'expense')}'
        " + ${sum('destination_wallet_id', 'transfer')} - ${sum('source_wallet_id', 'transfer')})";
  }

  Future<List<WalletModel>> getAll({bool includeArchived = false}) async {
    final database = await _db.database;
    final where = includeArchived ? '' : 'WHERE w.is_archived = 0';
    // Saldo dinamis tiap wallet (PRD Bab 7), satu query untuk semua wallet.
    final maps = await database.rawQuery(
      'SELECT w.*, ${_balanceSql(withDate: false)} AS balance '
      'FROM wallets w $where ORDER BY w.name ASC',
    );
    return maps
        .map((m) => WalletModel.fromMap(m, calculatedBalance: (m['balance'] as num).toInt()))
        .toList();
  }

  Future<WalletModel?> getById(String id) async {
    final database = await _db.database;
    final maps = await database.rawQuery(
      'SELECT w.*, ${_balanceSql(withDate: false)} AS balance FROM wallets w WHERE w.id = ?',
      [id],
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
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> delete(String id) async {
    final database = await _db.database;
    // Hapus transaksi yang terkait dengan wallet ini agar tidak menjadi data orphan
    await database.delete(
      'transactions',
      where: 'wallet_id = ? OR source_wallet_id = ? OR destination_wallet_id = ?',
      whereArgs: [id, id, id],
    );
    return database.delete('wallets', where: 'id = ?', whereArgs: [id]);
  }

  /// Menghitung saldo wallet secara akurat sesuai PRD Bab 7:
  /// Saldo = saldo awal + pemasukan - pengeluaran + transfer masuk - transfer keluar
  /// Jika upToLocalDate diberikan, hanya memperhitungkan transaksi hingga tanggal tersebut.
  Future<int> getWalletBalance(String walletId, {String? upToLocalDate}) async {
    final database = await _db.database;
    final withDate = upToLocalDate != null;
    final rows = await database.rawQuery(
      'SELECT ${_balanceSql(withDate: withDate)} AS balance FROM wallets w WHERE w.id = ?',
      [if (withDate) ...List.filled(4, upToLocalDate), walletId],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['balance'] as num).toInt();
  }

  /// Menghitung total saldo seluruh wallet aktif saat ini
  Future<int> getTotalBalance() async {
    final wallets = await getAll(includeArchived: false);
    return wallets.fold<int>(0, (sum, w) => sum + w.currentBalance);
  }
}
