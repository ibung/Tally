import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';

/// Tes kuota terhadap database SQLite sungguhan (sqflite ffi).
void main() {
  late Directory tmp;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('tally_budget_');
    await databaseFactory.setDatabasesPath(tmp.path);
  });

  tearDown(() async {
    await DatabaseHelper.instance.closeDatabase();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, Object?> budgetRow(String id, String period, int limit, String start, String? end) => {
        'id': id,
        'name': id,
        'daily_limit': limit,
        'start_date': start,
        'end_date': end,
        'period': period,
        'is_active': 1,
        'created_at': '2026-11-01T00:00:00.000',
        'updated_at': '2026-11-01T00:00:00.000',
      };

  test('kuota mingguan & bebas lama dikonversi jadi harian saat database dibuka', () async {
    final db = await DatabaseHelper.instance.database;
    await db.insert('daily_budgets', budgetRow('mingguan', 'weekly', 150000, '2026-11-02', '2026-11-08'));
    await db.insert('daily_budgets', budgetRow('bebas', 'custom', 100000, '2026-11-01', '2026-11-10'));
    await db.insert('daily_budgets', budgetRow('bebas-rusak', 'custom', 30000, '2026-11-01', null));
    await db.insert('daily_budgets', budgetRow('kos', 'monthly', 1200000, '2026-11-01', '2026-11-30'));

    await DatabaseHelper.instance.reopenDatabase();
    final budgets = await BudgetRepository().getAll(includeInactive: true);
    final byId = {for (final b in budgets) b.id: b};

    // 150.000 / 7 = 21.428,57 -> dibulatkan ke atas per Rp 1.000
    expect(byId['mingguan']!.period, BudgetPeriod.daily);
    expect(byId['mingguan']!.dailyLimit, 22000);
    expect(byId['mingguan']!.baseEndDate, isNull);
    // 100.000 / 10 hari
    expect(byId['bebas']!.period, BudgetPeriod.daily);
    expect(byId['bebas']!.dailyLimit, 10000);
    // Tanpa rentang valid: durasi dianggap 1 hari
    expect(byId['bebas-rusak']!.dailyLimit, 30000);
    // Bulanan tidak disentuh
    expect(byId['kos']!.period, BudgetPeriod.monthly);
    expect(byId['kos']!.dailyLimit, 1200000);

    final raw = await (await DatabaseHelper.instance.database)
        .query('daily_budgets', where: "period IN ('weekly','custom')");
    expect(raw, isEmpty);
  });

  test('monthSpent menjumlah pengeluaran kuota selama bulan kalender saja', () async {
    final db = await DatabaseHelper.instance.database;
    final wallet = (await db.query('wallets', limit: 1)).firstOrNull;
    final walletId = wallet?['id'] as String? ?? 'w1';
    if (wallet == null) {
      await db.insert('wallets', {
        'id': walletId,
        'name': 'Tunai',
        'type': 'cash',
        'opening_balance': 0,
        'is_archived': 0,
        'created_at': '2026-11-01T00:00:00.000',
        'updated_at': '2026-11-01T00:00:00.000',
      });
    }
    await db.insert('daily_budgets', budgetRow('makan', 'daily', 25000, '2026-11-01', null));

    var n = 0;
    Future<void> expense(String date, int amount, {String? note, String type = 'expense'}) {
      n++;
      return db.insert('transactions', {
        'id': 'tx$n',
        'type': type,
        'amount': amount,
        'wallet_id': walletId,
        'budget_id': 'makan',
        'occurred_at': '${date}T12:00:00.000',
        'local_date': date,
        'note': note,
        'created_at': '${date}T12:00:00.000',
        'updated_at': '${date}T12:00:00.000',
      });
    }

    await expense('2026-11-30', 40000); // bulan lalu: tidak dihitung
    await expense('2026-12-01', 20000);
    await expense('2026-12-10', 30000);
    await expense('2026-12-31', 5000);
    await expense('2027-01-01', 70000); // bulan depan: tidak dihitung
    await expense('2026-12-11', 9000, note: 'Koreksi saldo'); // bukan pengeluaran nyata

    final dec = (await BudgetRepository().getAll(forLocalDate: '2026-12-10')).single;
    expect(dec.monthSpent, 55000);
    expect(dec.spent, 30000); // harian: hanya tanggal acuan
    expect(dec.planForMonth(DateTime(2026, 12, 10)), 25000 * 31);

    final byId = await BudgetRepository().getById('makan', forLocalDate: '2026-11-15');
    expect(byId!.monthSpent, 40000);
  });
}
