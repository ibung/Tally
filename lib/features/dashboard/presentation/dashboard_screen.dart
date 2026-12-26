import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/dashboard/presentation/widgets/balance_hero.dart';
import 'package:tally/features/dashboard/presentation/widgets/budget_overview_card.dart';
import 'package:tally/features/dashboard/presentation/widgets/daily_cash_flow_card.dart';
import 'package:tally/features/dashboard/presentation/widgets/day_navigator.dart';
import 'package:tally/features/dashboard/presentation/widgets/day_transactions.dart';
import 'package:tally/features/dashboard/presentation/widgets/load_error.dart';
import 'package:tally/features/dashboard/presentation/widgets/sync_banner.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/widgets/ui.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.home, child: _DashboardBody());
}

class _DashboardBody extends ConsumerWidget {
  const _DashboardBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedDate = ref.watch(selectedTransactionDateProvider);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => TransactionFormSheet.show(context, date: selectedDate),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Catat'),
      ),
      body: RefreshIndicator(
        backgroundColor: AppTheme.cardBg(context),
        onRefresh: () => refreshHome(ref),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BalanceHero(),
                    SyncBanner(),
                    SizedBox(height: 12),
                    DayNavigator(),
                    SizedBox(height: 12),
                    DailyCashFlowCard(),
                    SizedBox(height: 12),
                    BudgetOverviewCard(),
                  ],
                ),
              ),
            ),
            const SliverPadding(
              padding: kScreenPadding,
              sliver: SliverToBoxAdapter(child: _TransactionsHeader()),
            ),
            SliverPadding(
              // Ruang bawah supaya baris terakhir tidak tertutup tombol Catat
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
              sliver: SliverList.list(children: const [DayTransactions()]),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransactionsHeader extends ConsumerWidget {
  const _TransactionsHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Label "Hari ini" harus ikut berubah saat hari berganti.
    ref.watch(todayProvider);
    final count = ref.watch(transactionsProvider).valueOrNull?.length ?? 0;
    return SectionHeader(
      'Transaksi',
      badge: count > 0 ? TagChip('$count') : null,
      trailing: Text(
        DateFormatter.formatRelative(ref.watch(selectedTransactionDateProvider)),
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
      ),
    );
  }
}
