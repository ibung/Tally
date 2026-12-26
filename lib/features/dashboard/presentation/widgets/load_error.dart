import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Membaca ulang semua angka di Beranda: tarik untuk memuat ulang dan tombol "Coba lagi".
Future<void> refreshHome(WidgetRef ref) async {
  ref.invalidate(currentMonthBudgetSummaryProvider);
  ref.invalidate(dailySummaryProvider);
  await Future.wait([
    ref.read(transactionsProvider.notifier).refresh(),
    ref.read(budgetsProvider.notifier).refresh(),
    ref.read(walletsProvider.notifier).refresh(),
  ]);
}

/// Pengganti kartu yang datanya gagal dibaca, supaya tidak menghilang diam-diam.
class LoadErrorCard extends ConsumerWidget {
  final String message;

  const LoadErrorCard(this.message, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 20, color: AppTheme.error(context)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: TextStyle(fontSize: 13, color: AppTheme.textPrimary(context))),
            ),
            TextButton(onPressed: () => refreshHome(ref), child: const Text('Coba lagi')),
          ],
        ),
      );
}
