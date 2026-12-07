import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/core/services/drive_sync_service.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository();
});

/// Tanggal lokal acuan untuk memantau kuota (default: hari ini)
final selectedDateForBudgetsProvider = StateProvider<DateTime>((ref) {
  return DateTime.now();
});

class BudgetsNotifier extends AsyncNotifier<List<DailyBudgetModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<DailyBudgetModel>> build() async {
    final date = ref.watch(selectedDateForBudgetsProvider);
    final localDate = DateFormatter.toLocalDate(date);
    return _fetchBudgets(localDate);
  }

  Future<List<DailyBudgetModel>> _fetchBudgets(String localDate) async {
    final repo = ref.read(budgetRepositoryProvider);
    return repo.getAll(includeInactive: true, forLocalDate: localDate);
  }

  Future<void> refresh() async {
    final date = ref.read(selectedDateForBudgetsProvider);
    final localDate = DateFormatter.toLocalDate(date);
    state = await AsyncValue.guard(() => _fetchBudgets(localDate));
  }

  Future<void> createBudget({
    required String name,
    required int dailyLimit,
    BudgetPeriod period = BudgetPeriod.daily,
    String? startDate,
    String? endDate,
  }) async {
    final repo = ref.read(budgetRepositoryProvider);
    final now = DateTime.now();
    final defaultStartDate = startDate ?? DateFormatter.toLocalDate(now);

    final budget = DailyBudgetModel(
      id: _uuid.v4(),
      name: name.trim(),
      dailyLimit: dailyLimit,
      startDate: defaultStartDate,
      endDate: endDate,
      period: period,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );

    await repo.insert(budget);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> updateBudget({
    required String id,
    required String name,
    required int dailyLimit,
    BudgetPeriod? period,
    String? startDate,
    String? endDate,
  }) async {
    final repo = ref.read(budgetRepositoryProvider);
    final current = state.valueOrNull?.firstWhere((b) => b.id == id);
    if (current == null) return;

    final updated = current.copyWith(
      name: name.trim(),
      dailyLimit: dailyLimit,
      period: period ?? current.period,
      startDate: startDate ?? current.startDate,
      endDate: endDate,
      updatedAt: DateTime.now(),
    );

    await repo.update(updated);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> toggleActive(String id, bool isActive) async {
    final repo = ref.read(budgetRepositoryProvider);
    await repo.setActive(id, isActive);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> deleteBudget(String id) async {
    final repo = ref.read(budgetRepositoryProvider);
    await repo.delete(id);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }
}

final budgetsProvider = AsyncNotifierProvider<BudgetsNotifier, List<DailyBudgetModel>>(() {
  return BudgetsNotifier();
});

/// Filter periode kuota yang dipilih pada tampilan (null = Semua)
final selectedBudgetPeriodFilterProvider = StateProvider<BudgetPeriod?>((ref) => null);

/// Ringkasan kolektif kuota untuk satu bulan kalender (tanggal 1 s/d akhir bulan).
/// Sisa kuota seluruh kategori dihimpun menjadi 'Tabungan/Sisa', dan kelebihan
/// pengeluaran suatu kuota ditutup dari Tabungan/Sisa.
class BudgetMonthSummary {
  /// Rencana kuota bulan ini (harian x jumlah hari aktif + bulanan).
  final int totalLimit;

  /// Pengeluaran yang tercatat ke kuota selama bulan ini.
  final int totalSpent;

  /// Kelebihan pengeluaran kuota yang ditutup dari Tabungan/Sisa.
  final int deficitsCovered;

  /// Rencana kuota yang belum terpakai (per kuota, tidak pernah negatif).
  final int pendingPlan;

  const BudgetMonthSummary({
    required this.totalLimit,
    required this.totalSpent,
    required this.deficitsCovered,
    required this.pendingPlan,
  });

  /// Tabungan/Sisa: rencana dikurangi terpakai (negatif = defisit).
  int get remaining => totalLimit - totalSpent;
  bool get hasDeficitCovered => deficitsCovered > 0;

  /// Hanya kuota aktif yang dihitung.
  factory BudgetMonthSummary.from(Iterable<DailyBudgetModel> budgets, DateTime month) {
    var limit = 0, spent = 0, deficits = 0, pending = 0;
    for (final b in budgets.where((b) => b.isActive)) {
      final plan = b.planForMonth(month);
      limit += plan;
      spent += b.monthSpent;
      if (b.monthSpent > plan) {
        deficits += b.monthSpent - plan;
      } else {
        pending += plan - b.monthSpent;
      }
    }
    return BudgetMonthSummary(
      totalLimit: limit,
      totalSpent: spent,
      deficitsCovered: deficits,
      pendingPlan: pending,
    );
  }
}

final budgetMonthSummaryProvider = Provider<BudgetMonthSummary>((ref) {
  final budgets = ref.watch(budgetsProvider).valueOrNull ?? [];
  final month = ref.watch(selectedDateForBudgetsProvider);
  return BudgetMonthSummary.from(budgets, month);
});

/// Ringkasan kuota bulan berjalan, terlepas dari tanggal yang sedang dibuka
/// di Beranda/Kuota. Dimuat ulang setiap daftar kuota berubah.
final currentMonthBudgetSummaryProvider = FutureProvider<BudgetMonthSummary>((ref) async {
  ref.watch(budgetsProvider);
  final now = DateTime.now();
  final budgets = await ref
      .read(budgetRepositoryProvider)
      .getAll(forLocalDate: DateFormatter.toLocalDate(now));
  return BudgetMonthSummary.from(budgets, now);
});

/// Perkiraan uang tersisa di akhir bulan berjalan:
/// total saldo saat ini dikurangi rencana kuota bulan ini yang belum terpakai.
/// Null selama ringkasan kuota masih dimuat.
final budgetMonthEndEstimateProvider = Provider<int?>((ref) {
  final summary = ref.watch(currentMonthBudgetSummaryProvider).valueOrNull;
  if (summary == null) return null;
  return ref.watch(totalActiveBalanceProvider) - summary.pendingPlan;
});
