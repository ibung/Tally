import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

// Fake in-memory repository for daily budget unit testing
class _NoWallets extends WalletRepository {
  @override
  Future<List<WalletModel>> getAll({bool includeArchived = false}) async => [];
}

class _NoTransactions extends TransactionRepository {
  @override
  Future<List<TransactionModel>> getAll({
    String? walletId,
    String? type,
    String? localDate,
    String? startDate,
    String? endDate,
    String? searchQuery,
    String? categoryId,
    int limit = -1,
    int offset = 0,
  }) async =>
      [];
}

class FakeBudgetRepository implements BudgetRepository {
  final List<DailyBudgetModel> _budgets = [];

  @override
  Future<List<DailyBudgetModel>> getAll({
    bool includeInactive = false,
    String? forLocalDate,
  }) async {
    if (includeInactive) return List.from(_budgets);
    return _budgets.where((b) => b.isActive).toList();
  }

  @override
  Future<DailyBudgetModel?> getById(String id, {String? forLocalDate}) async {
    try {
      return _budgets.firstWhere((b) => b.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int> insert(DailyBudgetModel budget) async {
    _budgets.add(budget);
    return 1;
  }

  @override
  Future<int> update(DailyBudgetModel budget) async {
    final idx = _budgets.indexWhere((b) => b.id == budget.id);
    if (idx != -1) {
      _budgets[idx] = budget;
      return 1;
    }
    return 0;
  }

  @override
  Future<int> setActive(String id, bool isActive) async {
    final idx = _budgets.indexWhere((b) => b.id == id);
    if (idx != -1) {
      _budgets[idx] = _budgets[idx].copyWith(isActive: isActive);
      return 1;
    }
    return 0;
  }

  @override
  Future<int> delete(String id) async {
    _budgets.removeWhere((b) => b.id == id);
    return 1;
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  group('Daily Budgets Provider Unit Tests', () {
    late FakeBudgetRepository fakeRepo;
    late ProviderContainer container;

    setUp(() {
      fakeRepo = FakeBudgetRepository();
      container = ProviderContainer(
        overrides: [
          budgetRepositoryProvider.overrideWithValue(fakeRepo),
          // Desember 2026 = 31 hari
          selectedDateForBudgetsProvider.overrideWith((ref) => DateTime(2026, 12, 10)),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('Initial budgets list is empty and summary is 0', () async {
      final budgets = await container.read(budgetsProvider.future);
      expect(budgets, isEmpty);

      final summary = container.read(budgetMonthSummaryProvider);
      expect(summary.totalLimit, 0);
      expect(summary.totalSpent, 0);
      expect(summary.remaining, 0);
    });

    test('Creating a daily budget adds it to the list and updates monthly summary', () async {
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Makan',
            dailyLimit: 50000,
            startDate: '2026-12-01',
          );

      final budgets = await container.read(budgetsProvider.future);
      expect(budgets.length, 1);
      expect(budgets.first.name, 'Makan');
      expect(budgets.first.dailyLimit, 50000);
      expect(budgets.first.isActive, true);

      // Harian x 31 hari di Desember
      final summary = container.read(budgetMonthSummaryProvider);
      expect(summary.totalLimit, 1550000);
      expect(summary.totalSpent, 0);
      expect(summary.remaining, 1550000);
    });

    test('Inactive budget is excluded from summary calculation', () async {
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Makan',
            dailyLimit: 50000,
            startDate: '2026-12-01',
          );
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Kopi',
            dailyLimit: 25000,
            startDate: '2026-12-01',
          );

      var budgets = await container.read(budgetsProvider.future);
      expect(container.read(budgetMonthSummaryProvider).totalLimit, 75000 * 31);

      // Deactivate Kopi
      final kopiId = budgets.firstWhere((b) => b.name == 'Kopi').id;
      await container.read(budgetsProvider.notifier).toggleActive(kopiId, false);

      budgets = await container.read(budgetsProvider.future);
      expect(budgets.firstWhere((b) => b.id == kopiId).isActive, false);

      // Only Makan is active
      final summary = container.read(budgetMonthSummaryProvider);
      expect(summary.totalLimit, 50000 * 31);
    });

    test('Updating a daily budget modifies its name and limit', () async {
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Makan Siang',
            dailyLimit: 40000,
          );

      final budgetId = (await container.read(budgetsProvider.future)).first.id;
      await container.read(budgetsProvider.notifier).updateBudget(
            id: budgetId,
            name: 'Makan Siang & Malam',
            dailyLimit: 80000,
          );

      final updated = (await container.read(budgetsProvider.future)).first;
      expect(updated.name, 'Makan Siang & Malam');
      expect(updated.dailyLimit, 80000);
    });

    test('planForMonth: harian dihitung sejak tanggal mulai, bulanan dihitung sekali', () {
      final now = DateTime(2026, 12, 1);
      DailyBudgetModel make(BudgetPeriod period, String start, int limit) => DailyBudgetModel(
            id: start,
            name: 'x',
            dailyLimit: limit,
            startDate: start,
            period: period,
            createdAt: now,
            updatedAt: now,
          );
      final dec = DateTime(2026, 12, 15);

      expect(make(BudgetPeriod.daily, '2026-11-03', 25000).planForMonth(dec), 25000 * 31);
      expect(make(BudgetPeriod.daily, '2026-12-20', 25000).planForMonth(dec), 25000 * 12);
      expect(make(BudgetPeriod.daily, '2027-01-05', 25000).planForMonth(dec), 0);
      expect(make(BudgetPeriod.monthly, '2026-11-25', 1200000).planForMonth(dec), 1200000);
      expect(make(BudgetPeriod.monthly, '2027-01-01', 1200000).planForMonth(dec), 0);
      // Februari 2027 = 28 hari
      expect(make(BudgetPeriod.daily, '2026-11-03', 10000).planForMonth(DateTime(2027, 2, 1)), 280000);
    });

    test('BudgetMonthSummary: kelebihan kuota ditutup dari Tabungan/Sisa', () {
      final now = DateTime(2026, 12, 1);
      final budgets = [
        DailyBudgetModel(
          id: 'makan',
          name: 'Makan',
          dailyLimit: 25000,
          startDate: '2026-12-01',
          createdAt: now,
          updatedAt: now,
          monthSpent: 800000, // rencana 775.000 -> lebih 25.000
        ),
        DailyBudgetModel(
          id: 'kos',
          name: 'Kos',
          dailyLimit: 1200000,
          startDate: '2026-12-01',
          period: BudgetPeriod.monthly,
          createdAt: now,
          updatedAt: now,
        ),
        DailyBudgetModel(
          id: 'off',
          name: 'Nonaktif',
          dailyLimit: 999000,
          startDate: '2026-12-01',
          isActive: false,
          createdAt: now,
          updatedAt: now,
          monthSpent: 5000,
        ),
      ];

      final summary = BudgetMonthSummary.from(budgets, DateTime(2026, 12, 10));
      expect(summary.totalLimit, 1975000);
      expect(summary.totalSpent, 800000);
      expect(summary.remaining, 1175000);
      expect(summary.deficitsCovered, 25000);
      expect(summary.hasDeficitCovered, true);
      expect(summary.pendingPlan, 1200000);
    });

    test('Perkiraan sisa akhir bulan = saldo - kuota bulan berjalan yang belum terpakai', () async {
      final now = DateTime.now();
      final repo = FakeBudgetRepository();
      final c = ProviderContainer(overrides: [
        budgetRepositoryProvider.overrideWithValue(repo),
        totalActiveBalanceProvider.overrideWithValue(3000000),
        walletRepositoryProvider.overrideWithValue(_NoWallets()),
        transactionRepositoryProvider.overrideWithValue(_NoTransactions()),
        selectedDateForBudgetsProvider.overrideWith((ref) => now),
      ]);
      addTearDown(c.dispose);
      c.listen(budgetMonthEndEstimateProvider, (_, __) {});

      await c.read(budgetsProvider.notifier).createBudget(
            name: 'Kos',
            dailyLimit: 1200000,
            period: BudgetPeriod.monthly,
            startDate: DateFormatter.toLocalDate(DateTime(now.year, now.month, 1)),
          );
      await c.read(budgetsProvider.future);
      await c.read(currentMonthBudgetSummaryProvider.future);
      await pumpEventQueue();
      expect(c.read(budgetMonthEndEstimateProvider), 1800000);

      // Tanggal acuan lain (mis. navigator Beranda mundur) tidak mengubah estimasi bulan berjalan
      c.read(selectedDateForBudgetsProvider.notifier).state = DateTime(now.year, now.month - 1, 5);
      await c.read(budgetsProvider.future);
      await c.read(currentMonthBudgetSummaryProvider.future);
      expect(c.read(budgetMonthEndEstimateProvider), 1800000);
    });

    test('Periode lama weekly/custom dibaca sebagai harian', () {
      expect(BudgetPeriod.fromString('weekly'), BudgetPeriod.daily);
      expect(BudgetPeriod.fromString('custom'), BudgetPeriod.daily);
      expect(BudgetPeriod.fromString('monthly'), BudgetPeriod.monthly);
      expect(BudgetPeriod.values, [BudgetPeriod.daily, BudgetPeriod.monthly]);
    });

    test('Creating a monthly budget stores period and date range correctly', () async {
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Biaya Hidup Bulanan',
            dailyLimit: 2500000,
            period: BudgetPeriod.monthly,
            startDate: '2026-10-01',
            endDate: '2026-10-31',
          );

      final budgets = await container.read(budgetsProvider.future);
      final monthlyBudget = budgets.firstWhere((b) => b.name == 'Biaya Hidup Bulanan');
      expect(monthlyBudget.period, BudgetPeriod.monthly);
      expect(monthlyBudget.isMonthly, true);
      expect(monthlyBudget.isDaily, false);
      expect(monthlyBudget.startDate, '2026-10-01');
      expect(monthlyBudget.endDate, '2026-10-31');
      expect(monthlyBudget.dailyLimit, 2500000);
    });

    test('Updating a budget period changes its period and dates', () async {
      await container.read(budgetsProvider.notifier).createBudget(
            name: 'Kopi',
            dailyLimit: 20000,
            period: BudgetPeriod.daily,
            startDate: '2026-10-12',
          );

      final budgetId = (await container.read(budgetsProvider.future)).first.id;
      await container.read(budgetsProvider.notifier).updateBudget(
            id: budgetId,
            name: 'Kopi Bulanan',
            dailyLimit: 400000,
            period: BudgetPeriod.monthly,
            startDate: '2026-10-01',
            endDate: '2026-10-31',
          );

      final updated = (await container.read(budgetsProvider.future)).first;
      expect(updated.name, 'Kopi Bulanan');
      expect(updated.period, BudgetPeriod.monthly);
      expect(updated.dailyLimit, 400000);
      expect(updated.endDate, '2026-10-31');
    });

    test('calculateActiveCycle rolls monthly budget created in October to November correctly', () {
      final novTarget = DateTime(2026, 11, 2);

      final cycle = DailyBudgetModel.calculateActiveCycle(
        period: BudgetPeriod.monthly,
        targetDate: novTarget,
      );

      expect(cycle.startDate, DateTime(2026, 11, 1));
      expect(cycle.endDate, DateTime(2026, 11, 30));
    });

    test('DailyBudgetModel.fromMap computes active cycle while preserving base dates', () {
      final map = {
        'id': 'b-1',
        'name': 'Makan Bulanan',
        'daily_limit': 1500000,
        'start_date': '2026-10-01',
        'end_date': '2026-10-31',
        'period': 'monthly',
        'is_active': 1,
        'created_at': '2026-10-01T00:00:00.000',
        'updated_at': '2026-10-01T00:00:00.000',
      };

      final budget = DailyBudgetModel.fromMap(map, forDate: DateTime(2026, 11, 2));
      expect(budget.startDate, '2026-11-01');
      expect(budget.endDate, '2026-11-30');
      expect(budget.baseStartDate, '2026-10-01');
      expect(budget.baseEndDate, '2026-10-31');

      final savedMap = budget.toMap();
      expect(savedMap['start_date'], '2026-10-01');
      expect(savedMap['end_date'], '2026-10-31');
    });

    test('DateFormatter.formatFullDateWithDay formats date with day name and full month', () {
      final date = DateTime(2026, 10, 31);
      final formatted = DateFormatter.formatFullDateWithDay(date);
      expect(formatted, 'Sabtu, 31 Oktober 2026');
    });
  });
}
