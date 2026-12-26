import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';

class HistoryFilterState {
  final String? searchQuery;
  final TransactionType? type;
  final String? walletId;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? categoryId;
  final String? categoryName; // label chip filter kategori

  const HistoryFilterState({
    this.searchQuery,
    this.type,
    this.walletId,
    this.startDate,
    this.endDate,
    this.categoryId,
    this.categoryName,
  });

  bool get hasSearch => searchQuery != null && searchQuery!.trim().isNotEmpty;

  bool get hasActiveFilter => activeFilterCount > 0;

  int get activeFilterCount => sheetFilterCount + (hasSearch ? 1 : 0);

  /// Filter yang diatur lewat lembar filter. Pencarian terlihat sendiri di kolomnya.
  int get sheetFilterCount => [
        type != null,
        walletId != null,
        startDate != null || endDate != null,
        categoryId != null,
      ].where((active) => active).length;

  /// Rentang tanggal untuk ditampilkan. Null = semua waktu.
  String? get rangeLabel {
    final start = startDate == null ? null : DateFormatter.formatDate(startDate!);
    final end = endDate == null ? null : DateFormatter.formatDate(endDate!);
    if (start == null && end == null) return null;
    if (end == null) return 'Mulai $start';
    if (start == null) return 'Sampai $end';
    return start == end ? start : '$start - $end';
  }

  /// Melepas dompet yang sudah dihapus, dan kategori yang sudah dihapus atau bukan milik jenis
  /// yang dipilih. Tanpa ini Riwayat kosong tanpa sebab yang terlihat. Daftar yang belum
  /// dimuat (null) tidak dipakai untuk memutuskan apa pun.
  HistoryFilterState pruned({List<WalletModel>? wallets, List<CategoryModel>? categories}) {
    final dropWallet =
        walletId != null && wallets != null && wallets.every((w) => w.id != walletId);
    final dropCategory = categoryId != null && !_categoryFits(categories);
    if (!dropWallet && !dropCategory) return this;
    return copyWith(clearWallet: dropWallet, clearCategory: dropCategory);
  }

  bool _categoryFits(List<CategoryModel>? categories) {
    if (type == TransactionType.transfer) return false;
    if (categoryId == kUncategorizedCategoryId || categories == null) return true;
    return categories
        .any((c) => c.id == categoryId && (type == null || c.type.value == type!.value));
  }

  HistoryFilterState copyWith({
    String? searchQuery,
    bool clearSearch = false,
    TransactionType? type,
    bool clearType = false,
    String? walletId,
    bool clearWallet = false,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    String? categoryId,
    String? categoryName,
    bool clearCategory = false,
  }) {
    return HistoryFilterState(
      searchQuery: clearSearch ? null : (searchQuery ?? this.searchQuery),
      type: clearType ? null : (type ?? this.type),
      walletId: clearWallet ? null : (walletId ?? this.walletId),
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      categoryName: clearCategory ? null : (categoryName ?? this.categoryName),
    );
  }

  HistoryFilterState reset() => const HistoryFilterState();
}

final historyFilterProvider = StateProvider<HistoryFilterState>((ref) {
  // Dompet atau kategori bisa hilang saat filter terpasang, termasuk lewat sinkron.
  void apply(HistoryFilterState next) {
    if (!identical(next, ref.controller.state)) ref.controller.state = next;
  }

  ref.listen(walletsProvider, (_, wallets) {
    if (wallets.isLoading || !wallets.hasValue) return;
    apply(ref.controller.state.pruned(wallets: wallets.requireValue));
  });
  ref.listen(categoriesProvider, (_, categories) {
    if (categories.isLoading || !categories.hasValue) return;
    apply(ref.controller.state.pruned(categories: categories.requireValue));
  });
  return const HistoryFilterState();
});

class HistoryNotifier extends AsyncNotifier<List<TransactionModel>> {
  @override
  Future<List<TransactionModel>> build() async {
    final filter = ref.watch(historyFilterProvider);
    ref.watch(transactionsVersionProvider);
    return _fetchTransactions(filter);
  }

  Future<List<TransactionModel>> _fetchTransactions(HistoryFilterState filter) async {
    final repo = ref.read(transactionRepositoryProvider);
    final startDateStr =
        filter.startDate != null ? DateFormatter.toLocalDate(filter.startDate!) : null;
    final endDateStr =
        filter.endDate != null ? DateFormatter.toLocalDate(filter.endDate!) : null;

    final transactions = await repo.getAll(
      walletId: filter.walletId,
      type: filter.type?.value,
      startDate: startDateStr,
      endDate: endDateStr,
      searchQuery: filter.searchQuery,
      categoryId: filter.categoryId,
    );
    // Transfer dan koreksi saldo memang tidak punya kategori, bukan lupa diberi kategori.
    if (filter.categoryId == kUncategorizedCategoryId) {
      return transactions
          .where((t) => t.type != TransactionType.transfer && !t.isCorrection)
          .toList();
    }
    return transactions;
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {}
  }
}

final historyTransactionsProvider =
    AsyncNotifierProvider<HistoryNotifier, List<TransactionModel>>(() {
  return HistoryNotifier();
});

/// Isi daftar terakhir. Tidak berubah selama pemuatan ulang, jadi yang diturunkan darinya hanya
/// dihitung lagi saat datanya benar-benar baru.
final _loadedTransactionsProvider = Provider<List<TransactionModel>>(
  (ref) => ref.watch(historyTransactionsProvider.select((v) => v.valueOrNull)) ?? const [],
);

/// Pengaruh [tx] pada arus kas. Transfer dan koreksi saldo bukan uang masuk atau keluar.
int _cashFlow(TransactionModel tx) {
  if (tx.isCorrection) return 0;
  return switch (tx.type) {
    TransactionType.income => tx.amount,
    TransactionType.expense => -tx.amount,
    TransactionType.transfer => 0,
  };
}

/// Ringkasan total transaksi yang sedang tampil pada riwayat
final historySummaryProvider =
    Provider<({int totalIncome, int totalExpense, int count})>((ref) {
  final transactions = ref.watch(_loadedTransactionsProvider);
  var income = 0;
  var expense = 0;
  for (final tx in transactions) {
    final flow = _cashFlow(tx);
    if (flow > 0) {
      income += flow;
    } else {
      expense -= flow;
    }
  }
  return (totalIncome: income, totalExpense: expense, count: transactions.length);
});

/// Satu baris pada daftar Riwayat: judul hari, atau transaksi di dalam kartu harinya.
sealed class HistoryItem {
  const HistoryItem();
}

class HistoryDay extends HistoryItem {
  final String localDate;

  /// Uang masuk dikurangi uang keluar pada hari itu.
  final int net;

  const HistoryDay(this.localDate, this.net);
}

class HistoryEntry extends HistoryItem {
  final TransactionModel tx;
  final bool isFirst;
  final bool isLast;

  const HistoryEntry(this.tx, {required this.isFirst, required this.isLast});
}

/// Daftar datar judul hari dan transaksi, supaya layar cukup membangun baris yang terlihat
/// walau satu hari berisi ratusan transaksi.
final historyItemsProvider = Provider<List<HistoryItem>>((ref) {
  final days = <String, List<TransactionModel>>{};
  for (final tx in ref.watch(_loadedTransactionsProvider)) {
    (days[tx.localDate] ??= []).add(tx);
  }
  return [
    for (final MapEntry(key: date, value: txs) in days.entries) ...[
      HistoryDay(date, txs.fold(0, (sum, tx) => sum + _cashFlow(tx))),
      for (final (i, tx) in txs.indexed)
        HistoryEntry(tx, isFirst: i == 0, isLast: i == txs.length - 1),
    ],
  ];
});
