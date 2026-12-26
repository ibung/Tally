import 'package:tally/core/utils/formatters.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';

/// Tanggal dari [day] dengan jam dari [now].
DateTime withTimeOf(DateTime day, DateTime now) =>
    DateTime(day.year, day.month, day.day, now.hour, now.minute, now.second);

/// Saldo [wallet] seandainya [old] (transaksi yang sedang diedit) belum pernah dicatat.
int availableBalance(WalletModel wallet, TransactionModel? old, DateTime today) {
  // Saldo hanya menghitung transaksi sampai hari ini, jadi yang akan datang belum ada di dalamnya.
  if (old == null || old.localDate.compareTo(DateFormatter.toLocalDate(today)) > 0) {
    return wallet.currentBalance;
  }
  int ifMine(String? walletId) => walletId == wallet.id ? old.amount : 0;
  final effect = switch (old.type) {
    TransactionType.income => ifMine(old.walletId),
    TransactionType.expense => -ifMine(old.walletId),
    TransactionType.transfer => ifMine(old.destinationWalletId) - ifMine(old.sourceWalletId),
  };
  return wallet.currentBalance - effect;
}

/// Alasan [amount] tidak bisa dibayar dari [payer], atau null jika bisa.
String? balanceProblem({
  required WalletModel payer,
  required int amount,
  required TransactionModel? old,
  required DateTime today,
}) {
  final available = availableBalance(payer, old, today);
  final after = available - amount;
  // Edit yang tidak menurunkan saldo (misalnya hanya mengganti catatan) selalu boleh, walaupun
  // dompetnya terlanjur minus.
  if (after >= 0 || after >= payer.currentBalance) return null;
  return 'Saldo ${payer.name} tidak mencukupi (Tersedia: ${CurrencyFormatter.format(available)})';
}

/// Sisa [budget] pada [localDate] seandainya [old] belum pernah dicatat. [budget] harus dibaca
/// untuk tanggal yang sama.
int budgetLeft(DailyBudgetModel budget, TransactionModel? old, String localDate) {
  final counted = old != null &&
      old.type == TransactionType.expense &&
      !old.isCorrection &&
      old.budgetId == budget.id &&
      (budget.isMonthly
          ? old.localDate.substring(0, 7) == localDate.substring(0, 7)
          : old.localDate == localDate);
  return budget.remaining + (counted ? old.amount : 0);
}
