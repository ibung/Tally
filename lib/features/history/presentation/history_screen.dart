import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/history/presentation/widgets/history_filter_bar.dart';
import 'package:tally/features/history/presentation/widgets/history_list.dart';
import 'package:tally/features/history/presentation/widgets/history_search_bar.dart';
import 'package:tally/features/history/presentation/widgets/history_summary_card.dart';
import 'package:tally/shared/widgets/ui.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.history, child: _HistoryBody());
}

class _HistoryBody extends ConsumerStatefulWidget {
  const _HistoryBody();

  @override
  ConsumerState<_HistoryBody> createState() => _HistoryBodyState();
}

class _HistoryBodyState extends ConsumerState<_HistoryBody> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() => ref.read(historyTransactionsProvider.notifier).refresh();

  @override
  Widget build(BuildContext context) {
    // Filter baru berarti daftar baru, jadi mulai dari atas. Muat ulang karena edit, hapus, atau
    // sinkron tidak lewat sini, sehingga posisi gulirnya tetap.
    ref.listen(historyFilterProvider, (_, __) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });

    return Scaffold(
      body: RefreshIndicator(
        backgroundColor: AppTheme.cardBg(context),
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            // Tetap di atas saat daftar digulir: cari dan filter adalah pekerjaan utama layar ini.
            PinnedHeaderSliver(
              child: ColoredBox(
                color: AppTheme.bg(context),
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 10),
                  child: HistorySearchBar(),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: HistoryFilterBar()),
            ...ref.watch(historyTransactionsProvider).when<List<Widget>>(
                  skipLoadingOnReload: true,
                  loading: () => const [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
                      ),
                    ),
                  ],
                  error: (_, __) => [
                    _Message(
                      child: EmptyState(
                        icon: Icons.error_outline_rounded,
                        title: 'Riwayat gagal dimuat',
                        message: 'Coba muat ulang sebentar lagi.',
                        actionLabel: 'Coba lagi',
                        onAction: _refresh,
                      ),
                    ),
                  ],
                  data: (transactions) => transactions.isEmpty
                      ? const [_Message(child: _EmptyHistory())]
                      : const [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
                            sliver: SliverToBoxAdapter(child: HistorySummaryCard()),
                          ),
                          HistoryList(),
                        ],
                ),
          ],
        ),
      ),
    );
  }
}

/// Kartu pesan pengganti daftar.
class _Message extends StatelessWidget {
  final Widget child;

  const _Message({required this.child});

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        sliver: SliverToBoxAdapter(
          child: AppCard(
            padding: EdgeInsets.zero,
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      );
}

class _EmptyHistory extends ConsumerWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(historyFilterProvider);
    // Selama memuat, daftar kosong ini masih hasil filter sebelumnya: jangan sebut riwayatnya kosong.
    final loading = ref.watch(historyTransactionsProvider.select((v) => v.isLoading));
    if (!filter.hasActiveFilter && !loading) {
      return const EmptyState(
        icon: Icons.receipt_long_rounded,
        title: 'Belum ada riwayat transaksi',
        message: 'Catat pemasukan, pengeluaran, atau transfer untuk melihat riwayat di sini.',
      );
    }
    return EmptyState(
      icon: Icons.search_off_rounded,
      title: 'Tidak ada transaksi ditemukan',
      message: filter.hasSearch && filter.sheetFilterCount == 0
          ? 'Tidak ada yang cocok dengan "${filter.searchQuery}". Coba kata lain.'
          : 'Coba ubah kata kunci atau lepas sebagian filter.',
      actionLabel: 'Reset filter',
      onAction: () =>
          ref.read(historyFilterProvider.notifier).state = const HistoryFilterState(),
    );
  }
}
