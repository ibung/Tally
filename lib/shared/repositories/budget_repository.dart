import 'package:sqflite/sqflite.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/transaction_model.dart';

class BudgetRepository {
  final DatabaseHelper _db;

  BudgetRepository({DatabaseHelper? db})
      : _db = db ?? DatabaseHelper.instance;

  Future<List<DailyBudgetModel>> getAll({
    bool includeInactive = false,
    String? forLocalDate,
  }) async {
    final database = await _db.database;
    final maps = await database.query(
      'daily_budgets',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return _withUsage(database, maps, forLocalDate);
  }

  Future<DailyBudgetModel?> getById(String id, {String? forLocalDate}) async {
    final database = await _db.database;
    final maps = await database.query('daily_budgets', where: 'id = ?', whereArgs: [id]);
    return (await _withUsage(database, maps, forLocalDate)).firstOrNull;
  }

  /// Melengkapi kuota dengan pemakaiannya pada [forLocalDate] (bawaan: hari ini).
  Future<List<DailyBudgetModel>> _withUsage(
    Database database,
    List<Map<String, Object?>> maps,
    String? forLocalDate,
  ) async {
    final day = forLocalDate != null ? DateFormatter.parseLocalDate(forLocalDate) : DateTime.now();
    final monthStart = DateTime(day.year, day.month, 1);
    final monthEnd = DateTime(day.year, day.month + 1, 0);
    final onDay = await _spent(database, day, day);
    final inMonth = await _spent(database, monthStart, monthEnd);
    final ahead = await _usedAhead(database, day, monthEnd);

    return [
      for (final map in maps)
        () {
          final budget = DailyBudgetModel.fromMap(map, forDate: day);
          final monthSpent = inMonth[budget.id] ?? 0;
          return budget.copyWith(
            spent: budget.isMonthly ? monthSpent : onDay[budget.id] ?? 0,
            monthSpent: monthSpent,
            usedAhead: ahead[budget.id] ?? 0,
          );
        }(),
    ];
  }

  /// Pengeluaran per kuota dari tanggal [from] s/d [to].
  Future<Map<String, int>> _spent(Database database, DateTime from, DateTime to) async {
    final rows = await database.rawQuery('''
      SELECT budget_id, SUM(amount) AS total
      FROM transactions
      WHERE budget_id IS NOT NULL AND type = 'expense'
        AND local_date BETWEEN ? AND ? AND ${TransactionModel.notCorrectionSql()}
      GROUP BY budget_id
    ''', [DateFormatter.toLocalDate(from), DateFormatter.toLocalDate(to)]);
    return {for (final r in rows) r['budget_id'] as String: (r['total'] as num).toInt()};
  }

  /// Jatah harian yang sudah terpakai dari [from] s/d [to], per hari paling banyak sebesar limit:
  /// kelebihan satu hari tidak mengurangi jatah hari lain.
  Future<Map<String, int>> _usedAhead(Database database, DateTime from, DateTime to) async {
    final rows = await database.rawQuery('''
      SELECT day.budget_id, SUM(MIN(day.total, b.daily_limit)) AS used
      FROM (
        SELECT budget_id, local_date, SUM(amount) AS total
        FROM transactions
        WHERE budget_id IS NOT NULL AND type = 'expense'
          AND local_date BETWEEN ? AND ? AND ${TransactionModel.notCorrectionSql()}
        GROUP BY budget_id, local_date
      ) day
      JOIN daily_budgets b ON b.id = day.budget_id AND day.local_date >= b.start_date
      GROUP BY day.budget_id
    ''', [DateFormatter.toLocalDate(from), DateFormatter.toLocalDate(to)]);
    return {for (final r in rows) r['budget_id'] as String: (r['used'] as num).toInt()};
  }

  Future<int> insert(DailyBudgetModel budget) async {
    final database = await _db.database;
    return database.insert('daily_budgets', budget.toMap());
  }

  Future<int> update(DailyBudgetModel budget) async {
    final database = await _db.database;
    return database.update(
      'daily_budgets',
      budget.copyWith(updatedAt: DateTime.now()).toMap(),
      where: 'id = ?',
      whereArgs: [budget.id],
    );
  }

  Future<int> setActive(String id, bool isActive) async {
    final database = await _db.database;
    return database.update(
      'daily_budgets',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> delete(String id) async {
    final database = await _db.database;
    return database.delete('daily_budgets', where: 'id = ?', whereArgs: [id]);
  }
}
