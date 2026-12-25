import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository();
});

/// Tanggal terpilih untuk filter transaksi dashboard
final selectedTransactionDateProvider = selectedDateProvider();

/// Counter untuk sinkronisasi otomatis provider lintas fitur (misal: riwayat transaksi)
final transactionsVersionProvider = StateProvider<int>((ref) => 0);

class TransactionsNotifier extends AsyncNotifier<List<TransactionModel>>
    with LedgerNotifier<List<TransactionModel>> {
  static const _uuid = Uuid();

  @override
  Future<List<TransactionModel>> build() async {
    final date = ref.watch(selectedTransactionDateProvider);
    return ref.read(transactionRepositoryProvider).getAll(localDate: DateFormatter.toLocalDate(date));
  }

  Future<void> createTransaction({
    required TransactionType type,
    required int amount,
    String? categoryId,
    String? walletId,
    String? sourceWalletId,
    String? destinationWalletId,
    String? budgetId,
    required DateTime occurredAt,
    String? note,
  }) async {
    _checkAmount(amount);
    final now = DateTime.now();

    final tx = TransactionModel(
      id: _uuid.v4(),
      type: type,
      amount: amount,
      categoryId: categoryId,
      walletId: walletId,
      sourceWalletId: sourceWalletId,
      destinationWalletId: destinationWalletId,
      budgetId: budgetId,
      occurredAt: occurredAt,
      localDate: DateFormatter.toLocalDate(occurredAt),
      note: _cleanNote(note),
      createdAt: now,
      updatedAt: now,
    );

    await ref.read(transactionRepositoryProvider).insert(tx);
    await commitChange();
  }

  Future<void> updateTransaction({
    required String id,
    required TransactionType type,
    required int amount,
    String? categoryId,
    String? walletId,
    String? sourceWalletId,
    String? destinationWalletId,
    String? budgetId,
    required DateTime occurredAt,
    String? note,
  }) async {
    _checkAmount(amount);
    final repo = ref.read(transactionRepositoryProvider);
    final current = await repo.getById(id);
    if (current == null) {
      throw const LedgerException('Transaksi ini sudah dihapus di HP lain.');
    }

    // Bukan copyWith: kolom yang dikosongkan harus benar-benar menjadi null.
    final updated = TransactionModel(
      id: current.id,
      type: type,
      amount: amount,
      categoryId: categoryId,
      walletId: walletId,
      sourceWalletId: sourceWalletId,
      destinationWalletId: destinationWalletId,
      budgetId: budgetId,
      occurredAt: occurredAt,
      localDate: DateFormatter.toLocalDate(occurredAt),
      // Koreksi saldo dikenali dari catatannya, jadi catatan itu tidak boleh hilang saat diedit.
      note: current.isCorrection ? current.note : _cleanNote(note),
      createdAt: current.createdAt,
      updatedAt: DateTime.now(),
    );

    await repo.update(updated);
    await commitChange();
  }

  Future<void> deleteTransaction(String id) async {
    await ref.read(transactionRepositoryProvider).delete(id);
    await commitChange();
  }

  static String? _cleanNote(String? note) {
    final text = note?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static void _checkAmount(int amount) {
    if (amount <= 0) throw const LedgerException('Nominal harus lebih dari Rp 0.');
    if (amount > CurrencyFormatter.maxAmount) {
      throw LedgerException('Nominal paling besar ${CurrencyFormatter.format(CurrencyFormatter.maxAmount)}.');
    }
  }
}

final transactionsProvider =
    AsyncNotifierProvider<TransactionsNotifier, List<TransactionModel>>(() {
  return TransactionsNotifier();
});

/// Ringkasan Pemasukan & Pengeluaran pada tanggal terpilih
final dailySummaryProvider = FutureProvider<({int income, int expense})>((ref) async {
  final date = ref.watch(selectedTransactionDateProvider);
  ref.watch(transactionsProvider);
  final localDate = DateFormatter.toLocalDate(date);
  final repo = ref.read(transactionRepositoryProvider);
  return repo.getDailySummary(localDate);
});

