import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/utils/formatters.dart';

class ReminderRepository {
  final DatabaseHelper _db;

  ReminderRepository({DatabaseHelper? db}) : _db = db ?? DatabaseHelper.instance;

  /// Apakah pada hari [day] sudah ada catatan: transaksi bertanggal hari itu, atau yang dibuat
  /// pada hari itu (mencatat transaksi kemarin tetap dihitung). Koreksi saldo tidak dihitung.
  Future<bool> hasRecordOn(DateTime day) async {
    final database = await _db.database;
    final localDate = DateFormatter.toLocalDate(day);
    final rows = await database.rawQuery('''
      SELECT 1 FROM transactions
      WHERE (local_date = ? OR substr(created_at, 1, 10) = ?)
        AND (note IS NULL OR LOWER(note) NOT LIKE '%koreksi saldo%')
      LIMIT 1
    ''', [localDate, localDate]);
    return rows.isNotEmpty;
  }
}
