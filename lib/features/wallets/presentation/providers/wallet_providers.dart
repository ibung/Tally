import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  return WalletRepository();
});

class WalletsNotifier extends AsyncNotifier<List<WalletModel>> with LedgerNotifier<List<WalletModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<WalletModel>> build() async {
    // Saldo dihitung sampai hari ini, jadi ikut berubah saat hari berganti.
    ref.watch(todayProvider);
    return ref.read(walletRepositoryProvider).getAll(includeArchived: true);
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
    await commitChange();
  }

  /// [targetBalance] hanya diisi jika pengguna mengubah saldonya. Selisih dengan saldo saat ini
  /// dicatat sebagai koreksi saldo hari ini.
  Future<void> updateWallet({
    required String id,
    required String name,
    required String type,
    int? targetBalance,
    String? icon,
    String? color,
  }) async {
    final repo = ref.read(walletRepositoryProvider);
    final current = await repo.getById(id);
    if (current == null) throw const LedgerException('Dompet ini sudah dihapus di HP lain.');

    final now = DateTime.now();
    final diff = targetBalance == null ? 0 : targetBalance - await repo.getWalletBalance(id);
    if (diff != 0) {
      await ref.read(transactionRepositoryProvider).insert(TransactionModel(
            id: _uuid.v4(),
            type: diff > 0 ? TransactionType.income : TransactionType.expense,
            amount: diff.abs(),
            walletId: id,
            occurredAt: now,
            localDate: DateFormatter.toLocalDate(now),
            note: TransactionModel.correctionNote,
            createdAt: now,
            updatedAt: now,
          ));
    }

    await repo.update(current.copyWith(
      name: name.trim(),
      type: type,
      icon: icon,
      color: color,
      updatedAt: now,
    ));
    await commitChange();
  }

  Future<void> toggleArchive(String id, bool archived) async {
    await ref.read(walletRepositoryProvider).archive(id, archived: archived);
    await commitChange();
  }

  Future<void> deleteWallet(String id) async {
    await ref.read(walletRepositoryProvider).delete(id);
    await commitChange();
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
