import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/swatches.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';

/// Warna tetap tiap kategori/dompet/kuota (id ke warna), sama di semua layar.
/// Diurutkan dari yang paling lama dibuat supaya item baru tidak mengubah warna
/// yang sudah dikenal pengguna.
final categorySwatchesProvider = Provider<Map<String, Swatch>>((ref) {
  final all = [...?ref.watch(categoriesProvider).valueOrNull];
  final result = <String, Swatch>{};
  // Pemasukan & pengeluaran tidak pernah tampil di grafik yang sama, jadi
  // masing-masing boleh memakai seluruh palet.
  for (final type in CategoryType.values) {
    final list = all.where((c) => c.type == type).toList()
      ..sort((a, b) => _byAge(a.createdAt, b.createdAt, a.id, b.id));
    result.addAll(Swatches.assign(
      list.map((c) => (id: c.id, hex: c.color, preferred: Visuals.categorySwatch(c.icon))),
    ));
  }
  return result;
});

final walletSwatchesProvider = Provider<Map<String, Swatch>>((ref) {
  final list = [...?ref.watch(walletsProvider).valueOrNull]
    ..sort((a, b) => _byAge(a.createdAt, b.createdAt, a.id, b.id));
  return Swatches.assign(
    list.map((w) => (id: w.id, hex: w.color, preferred: Visuals.walletSwatch(w.name, w.type))),
  );
});

final budgetSwatchesProvider = Provider<Map<String, Swatch>>((ref) {
  final list = [...?ref.watch(budgetsProvider).valueOrNull]
    ..sort((a, b) => _byAge(a.createdAt, b.createdAt, a.id, b.id));
  return Swatches.assign(
    list.map((b) => (id: b.id, hex: null, preferred: Visuals.budget(b.name).swatch)),
  );
});

int _byAge(DateTime a, DateTime b, String idA, String idB) {
  final byDate = a.compareTo(b);
  return byDate != 0 ? byDate : idA.compareTo(idB);
}

extension SwatchLookup on Map<String, Swatch> {
  Color colorOf(BuildContext context, String? id) =>
      (this[id] ?? Swatches.neutral).of(Theme.of(context).brightness);
}

/// Ikon & warna sebuah transaksi, dipakai Beranda, Riwayat, dan dialog detail.
({IconData icon, Color color}) transactionVisual(
  BuildContext context,
  TransactionModel tx,
  Map<String, Swatch> categorySwatches,
) {
  if (tx.isCorrection) return (icon: Icons.tune_rounded, color: AppTheme.warning(context));
  if (tx.type == TransactionType.transfer) {
    return (icon: Icons.swap_horiz_rounded, color: AppTheme.transfer(context));
  }
  return (
    icon: CategoryIconHelper.getIcon(tx.categoryIcon),
    color: categorySwatches.colorOf(context, tx.categoryId),
  );
}

/// Warna nominal menurut jenis transaksi.
Color transactionAmountColor(BuildContext context, TransactionModel tx) {
  if (tx.isCorrection) return AppTheme.textSecondary(context);
  return switch (tx.type) {
    TransactionType.income => AppTheme.income(context),
    TransactionType.expense => AppTheme.expense(context),
    TransactionType.transfer => AppTheme.transfer(context),
  };
}

/// Nominal dengan tanda: + masuk, - keluar, tanpa tanda untuk transfer.
String signedAmount(TransactionModel tx, String formatted) => switch (tx.type) {
      TransactionType.income => '+$formatted',
      TransactionType.expense => '-$formatted',
      TransactionType.transfer => formatted,
    };
