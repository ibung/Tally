import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/repositories/budget_repository.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository();
});

/// Tanggal lokal acuan untuk memantau kuota (default: hari ini)
final selectedDateForBudgetsProvider = selectedDateProvider();

class BudgetsNotifier extends AsyncNotifier<List<DailyBudgetModel>>
    with LedgerNotifier<List<DailyBudgetModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<DailyBudgetModel>> build() async {
    final date = ref.watch(selectedDateForBudgetsProvider);
    return ref
        .read(budgetRepositoryProvider)
        .getAll(includeInactive: true, forLocalDate: DateFormatter.toLocalDate(date));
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
    await commitChange();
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
    final current = await repo.getById(id);
    if (current == null) throw const LedgerException('Kuota ini sudah dihapus di HP lain.');

    // Bukan copyWith: tanggal akhir lama harus hilang saat bulanan diubah menjadi harian.
    await repo.update(DailyBudgetModel(
      id: current.id,
      name: name.trim(),
      dailyLimit: dailyLimit,
      startDate: startDate ?? current.baseStartDate ?? current.startDate,
      endDate: endDate,
      period: period ?? current.period,
      isActive: current.isActive,
      createdAt: current.createdAt,
      updatedAt: DateTime.now(),
    ));
    await commitChange();
  }

  Future<void> toggleActive(String id, bool isActive) async {
    await ref.read(budgetRepositoryProvider).setActive(id, isActive);
    await commitChange();
  }

  Future<void> deleteBudget(String id) async {
    await ref.read(budgetRepositoryProvider).delete(id);
    await commitChange();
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

  /// Rencana kuota yang masih akan dipakai mulai tanggal acuan s/d akhir bulan (per kuota,
  /// tidak pernah negatif). Lihat [DailyBudgetModel.pendingFrom].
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

  /// Hanya kuota aktif yang dihitung. [date] adalah tanggal acuan [budgets] dibaca.
  factory BudgetMonthSummary.from(Iterable<DailyBudgetModel> budgets, DateTime date) {
    var limit = 0, spent = 0, deficits = 0, pending = 0;
    for (final b in budgets.where((b) => b.isActive)) {
      final plan = b.planForMonth(date);
      limit += plan;
      spent += b.monthSpent;
      deficits += math.max(0, b.monthSpent - plan);
      pending += b.pendingFrom(date);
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
  ref.watch(transactionsVersionProvider);
  final today = ref.watch(todayProvider);
  final budgets = await ref
      .read(budgetRepositoryProvider)
      .getAll(forLocalDate: DateFormatter.toLocalDate(today));
  return BudgetMonthSummary.from(budgets, today);
});

/// Uang masuk dikurangi uang keluar yang sudah dicatat untuk besok s/d akhir bulan ini.
/// Belum masuk saldo hari ini, tapi sudah pasti ikut mengubah saldo akhir bulan.
final _upcomingNetProvider = FutureProvider<int>((ref) async {
  ref.watch(transactionsVersionProvider);
  final today = ref.watch(todayProvider);
  final wallets = await ref.watch(walletsProvider.future);
  final active = {for (final w in wallets.where((w) => !w.isArchived)) w.id};
  final upcoming = await ref.read(transactionRepositoryProvider).getAll(
        startDate: DateFormatter.toLocalDate(DateTime(today.year, today.month, today.day + 1)),
        endDate: DateFormatter.toLocalDate(DateTime(today.year, today.month + 1, 0)),
      );

  return upcoming.fold<int>(0, (net, t) {
    int into(String? walletId) => active.contains(walletId) ? t.amount : 0;
    return net +
        switch (t.type) {
          TransactionType.income => into(t.walletId),
          TransactionType.expense => -into(t.walletId),
          TransactionType.transfer => into(t.destinationWalletId) - into(t.sourceWalletId),
        };
  });
});

/// Perkiraan uang tersisa di akhir bulan berjalan: total saldo hari ini, ditambah transaksi yang
/// sudah dicatat untuk sisa bulan ini, dikurangi kuota yang masih akan terpakai.
/// Null selama datanya belum lengkap dimuat.
final budgetMonthEndEstimateProvider = Provider<int?>((ref) {
  final pending = ref.watch(currentMonthBudgetSummaryProvider).valueOrNull?.pendingPlan;
  final upcoming = ref.watch(_upcomingNetProvider).valueOrNull;
  final balance = ref.watch(walletsProvider).hasValue ? ref.watch(totalActiveBalanceProvider) : null;
  if (pending == null || upcoming == null || balance == null) return null;
  return balance + upcoming - pending;
});
