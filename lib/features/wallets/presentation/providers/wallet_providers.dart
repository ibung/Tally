import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';
import 'package:tally/core/services/drive_sync_service.dart';

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  return WalletRepository();
});

class WalletsNotifier extends AsyncNotifier<List<WalletModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<WalletModel>> build() async {
    return _fetchWallets();
  }

  Future<List<WalletModel>> _fetchWallets({bool includeArchived = true}) async {
    final repo = ref.read(walletRepositoryProvider);
    return repo.getAll(includeArchived: includeArchived);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(() => _fetchWallets());
  }

  Future<void> createWallet({
    required String name,
    required String type,
    required int openingBalance,
    String? icon,
    String? color,
  }) async {
    final repo = ref.read(walletRepositoryProvider);
    final now = DateTime.now();
    final wallet = WalletModel(
      id: _uuid.v4(),
      name: name.trim(),
      type: type,
      openingBalance: openingBalance,
      currentBalance: openingBalance,
      icon: icon,
      color: color,
      isArchived: false,
      createdAt: now,
      updatedAt: now,
    );

    await repo.insert(wallet);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> updateWallet({
    required String id,
    required String name,
    required String type,
    int? targetBalance,
    int? openingBalance,
    String? icon,
    String? color,
  }) async {
    final repo = ref.read(walletRepositoryProvider);
    final current = await repo.getById(id) ?? state.valueOrNull?.firstWhere((w) => w.id == id);
    if (current == null) return;

    // Koreksi saldo selalu dicatat hari ini: selisih antara saldo baru dan
    // saldo dompet saat ini (sama dengan yang tampil di tab Dompet).
    final newTarget = targetBalance ?? openingBalance;
    if (newTarget != null) {
      final balanceDiff = newTarget - await repo.getWalletBalance(id);
      if (balanceDiff != 0) {
        try {
          final txRepo = ref.read(transactionRepositoryProvider);
          final now = DateTime.now();

          final correctionTx = TransactionModel(
            id: _uuid.v4(),
            type: balanceDiff > 0 ? TransactionType.income : TransactionType.expense,
            amount: balanceDiff.abs(),
            walletId: id,
            occurredAt: now,
            localDate: DateFormatter.toLocalDate(now),
            note: 'Koreksi Saldo',
            createdAt: now,
            updatedAt: now,
          );

          await txRepo.insert(correctionTx);
          ref.read(transactionsVersionProvider.notifier).state++;
        } catch (_) {
          // Handled if transaction repo is unavailable (e.g. isolated unit tests)
        }
      }
    }

    final updated = current.copyWith(
      name: name.trim(),
      type: type,
      openingBalance: openingBalance ?? current.openingBalance,
      icon: icon,
      color: color,
      updatedAt: DateTime.now(),
    );

    await repo.update(updated);
    await refresh();
    try {
      ref.invalidate(dailySummaryProvider);
      ref.read(transactionsProvider.notifier).refresh();
    } catch (_) {}
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> toggleArchive(String id, bool archived) async {
    final repo = ref.read(walletRepositoryProvider);
    await repo.archive(id, archived: archived);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }

  Future<void> deleteWallet(String id) async {
    final repo = ref.read(walletRepositoryProvider);
    await repo.delete(id);
    await refresh();
    DriveSyncService.instance.triggerBackgroundSync();
  }
}

final walletsProvider = AsyncNotifierProvider<WalletsNotifier, List<WalletModel>>(() {
  return WalletsNotifier();
});

/// Total saldo dari seluruh wallet aktif saat ini
final totalActiveBalanceProvider = Provider<int>((ref) {
  final wallets = ref.watch(walletsProvider).valueOrNull ?? [];
  return wallets
      .where((w) => !w.isArchived)
      .fold<int>(0, (sum, w) => sum + w.currentBalance);
});
