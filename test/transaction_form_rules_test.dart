import 'package:flutter_test/flutter_test.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_rules.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';

final _today = DateTime(2026, 12, 25);

TransactionModel _tx(
  TransactionType type,
  int amount, {
  String? wallet,
  String? from,
  String? to,
  String? budget,
  String? note,
  DateTime? at,
}) {
  final day = at ?? _today;
  return TransactionModel(
    id: 'x',
    type: type,
    amount: amount,
    walletId: wallet,
    sourceWalletId: from,
    destinationWalletId: to,
    budgetId: budget,
    note: note,
    occurredAt: day,
    localDate: DateFormatter.toLocalDate(day),
    createdAt: day,
    updatedAt: day,
  );
}

WalletModel _wallet(String id, int balance) =>
    WalletModel(id: id, name: id, currentBalance: balance, createdAt: _today, updatedAt: _today);

DailyBudgetModel _budget(BudgetPeriod period, int spent) => DailyBudgetModel(
      id: 'Q',
      name: 'Q',
      dailyLimit: 25000,
      startDate: '2026-01-01',
      period: period,
      spent: spent,
      createdAt: _today,
      updatedAt: _today,
    );

void main() {
  group('Saldo yang tersedia saat mengedit', () {
    int available(int balance, TransactionModel? old) => availableBalance(_wallet('A', balance), old, _today);

    test('pengaruh transaksi lama dibatalkan, apa pun jenisnya', () {
      expect(available(100, null), 100);
      expect(available(100, _tx(TransactionType.expense, 30, wallet: 'A')), 130);
      expect(available(100, _tx(TransactionType.income, 30, wallet: 'A')), 70);
      expect(available(100, _tx(TransactionType.transfer, 30, from: 'A', to: 'B')), 130);
      expect(available(100, _tx(TransactionType.transfer, 30, from: 'B', to: 'A')), 70);
      expect(available(100, _tx(TransactionType.expense, 30, wallet: 'B')), 100);
    });

    test('transaksi lama yang belum terjadi tidak ada di saldo, jadi tidak dibatalkan', () {
      final tomorrow = _today.add(const Duration(days: 1));
      expect(available(100, _tx(TransactionType.expense, 30, wallet: 'A', at: tomorrow)), 100);
    });

    test('saldo minus ditolak, kecuali edit itu tidak menurunkan saldo', () {
      String? problem(int balance, int amount, [TransactionModel? old]) =>
          balanceProblem(payer: _wallet('A', balance), amount: amount, old: old, today: _today);
      expect(problem(100, 100), isNull);
      expect(problem(100, 101), contains('Saldo A tidak mencukupi'));
      final old = _tx(TransactionType.expense, 30, wallet: 'A');
      expect(problem(-50, 30, old), isNull);
      expect(problem(-50, 20, old), isNull);
      expect(problem(-50, 31, old), isNotNull);
      expect(problem(-50, 0), isNull);
    });
  });

  group('Sisa kuota saat mengedit', () {
    final spent = _tx(TransactionType.expense, 20000, budget: 'Q');

    test('nominal lama dikembalikan hanya pada periode yang sama', () {
      expect(budgetLeft(_budget(BudgetPeriod.daily, 20000), spent, '2026-12-25'), 25000);
      expect(budgetLeft(_budget(BudgetPeriod.daily, 0), spent, '2026-12-24'), 25000);
      expect(budgetLeft(_budget(BudgetPeriod.monthly, 20000), spent, '2026-12-01'), 25000);
      expect(budgetLeft(_budget(BudgetPeriod.monthly, 0), spent, '2026-11-25'), 25000);
    });

    test('kuota lain, pemasukan, dan koreksi saldo tidak dikembalikan', () {
      for (final old in [
        _tx(TransactionType.expense, 20000, budget: 'Lain'),
        _tx(TransactionType.income, 20000, budget: 'Q'),
        _tx(TransactionType.expense, 20000, budget: 'Q', note: 'Koreksi Saldo'),
      ]) {
        expect(budgetLeft(_budget(BudgetPeriod.daily, 5000), old, '2026-12-25'), 20000);
      }
    });
  });

  test('withTimeOf memakai tanggal yang dipilih dan jam yang diberikan', () {
    expect(withTimeOf(DateTime(2026, 1, 2, 3, 4), DateTime(2026, 12, 25, 10, 30, 5)),
        DateTime(2026, 1, 2, 10, 30, 5));
  });
}
