import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_card.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_form_sheet.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_hero_card.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_options_sheet.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class WalletsScreen extends StatelessWidget {
  const WalletsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.wallets, child: _WalletsView());
}

class _WalletsView extends ConsumerStatefulWidget {
  const _WalletsView();

  @override
  ConsumerState<_WalletsView> createState() => _WalletsViewState();
}

class _WalletsViewState extends ConsumerState<_WalletsView> {
  bool _archived = false;

  void _add() => WalletFormSheet.show(context);

  Future<void> _openOptions(WalletModel wallet) async {
    final action = await WalletOptionsSheet.show(
      context,
      wallet: wallet,
      color: ref.read(walletSwatchesProvider).colorOf(context, wallet.id),
    );
    if (!mounted) return;
    switch (action) {
      case null:
        break;
      case WalletAction.edit:
        await WalletFormSheet.show(context, wallet: wallet);
      case WalletAction.toggleArchive:
        await _toggleArchive(wallet);
      case WalletAction.delete:
        await _delete(wallet);
    }
  }

  Future<void> _toggleArchive(WalletModel wallet) async {
    final archive = !wallet.isArchived;
    if (archive) {
      final balance = wallet.currentBalance == 0
          ? ''
          : 'Saldonya, ${CurrencyFormatter.format(wallet.currentBalance)}, '
              'tidak lagi dihitung di total saldo. ';
      final ok = await confirmDialog(
        context,
        title: 'Arsipkan "${wallet.name}"?',
        message: 'Dompet ini tidak muncul lagi saat mencatat transaksi. $balance'
            'Riwayatnya tetap ada dan kamu bisa memulihkannya kapan saja.',
        confirmLabel: 'Arsipkan',
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    await _apply(
      () => ref.read(walletsProvider.notifier).toggleArchive(wallet.id, archive),
      done: 'Dompet "${wallet.name}" ${archive ? 'diarsipkan' : 'dipulihkan'}',
    );
  }

  Future<void> _delete(WalletModel wallet) async {
    final int count;
    try {
      count = await ref.read(walletRepositoryProvider).countOwnTransactions(wallet.id);
    } catch (_) {
      _notify('Gagal membaca transaksi dompet ini. Coba lagi.');
      return;
    }
    if (!mounted) return;
    final erased = count == 0
        ? 'Tidak ada transaksi yang ikut terhapus.'
        : '$count transaksi di dompet ini ikut terhapus dan tidak bisa dikembalikan.';
    final ok = await confirmDialog(
      context,
      title: 'Hapus "${wallet.name}"?',
      message: '$erased Transfer dengan dompet lain tetap ada, jadi saldo dompet lain tidak berubah.\n\n'
          'Kalau riwayatnya masih diperlukan, lebih aman arsipkan saja dompet ini.',
      confirmLabel: 'Hapus',
    );
    if (!ok || !mounted) return;
    await _apply(
      () => ref.read(walletsProvider.notifier).deleteWallet(wallet.id),
      done: 'Dompet "${wallet.name}" dihapus',
    );
  }

  Future<void> _apply(Future<void> Function() change, {required String done}) async {
    var message = done;
    try {
      await change();
    } catch (e) {
      message = e is LedgerException ? e.message : 'Gagal menyimpan. Coba lagi.';
    }
    _notify(message);
  }

  void _notify(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppTheme.bg(context),
        floatingActionButton: FloatingActionButton.extended(
          // Tab lain punya tombol sejenis; tag bawaan yang sama akan bentrok saat pindah halaman.
          heroTag: null,
          onPressed: _add,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah'),
        ),
        body: RefreshIndicator(
          color: AppTheme.accent(context),
          backgroundColor: AppTheme.cardBg(context),
          onRefresh: () => ref.read(walletsProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: ref.watch(walletsProvider).when(
                  skipLoadingOnReload: true,
                  loading: () => const [
                    SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
                  ],
                  error: (_, __) => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: EmptyState(
                          icon: Icons.error_outline_rounded,
                          title: 'Dompet gagal dimuat',
                          message: 'Datamu masih tersimpan di HP ini. Coba muat ulang.',
                          actionLabel: 'Muat ulang',
                          onAction: () => ref.invalidate(walletsProvider),
                        ),
                      ),
                    ),
                  ],
                  data: _content,
                ),
          ),
        ),
      );

  List<Widget> _content(List<WalletModel> all) {
    final shown = [
      for (final w in all)
        if (w.isArchived == _archived) w,
    ];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WalletHeroCard(
                total: ref.watch(totalActiveBalanceProvider),
                wallets: [
                  for (final w in all)
                    if (!w.isArchived) w,
                ],
                swatches: ref.watch(walletSwatchesProvider),
              ),
              const SizedBox(height: 24),
              SegmentedTabs<bool>(
                items: const [
                  (value: false, label: 'Aktif', icon: null, color: null),
                  (value: true, label: 'Diarsipkan', icon: null, color: null),
                ],
                value: _archived,
                onChanged: (archived) => setState(() => _archived = archived),
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        // Ruang bawah supaya dompet terakhir tidak tertutup tombol Tambah
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
        sliver: shown.isEmpty
            ? SliverToBoxAdapter(child: _empty())
            : _archived
                ? SliverToBoxAdapter(child: _archive(shown))
                : _activeGrid(shown),
      ),
    ];
  }

  /// Dua kartu sebaris, atau satu kalau teksnya diperbesar. Kartu terakhir yang sendirian
  /// melebar penuh.
  Widget _activeGrid(List<WalletModel> wallets) {
    final swatches = ref.watch(walletSwatchesProvider);
    final columns = MediaQuery.textScalerOf(context).scale(10) > 12.5 ? 1 : 2;
    return SliverList.separated(
      itemCount: (wallets.length / columns).ceil(),
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, row) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, wallet) in wallets.skip(row * columns).take(columns).indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: WalletCard(
                  key: ValueKey(wallet.id),
                  wallet: wallet,
                  color: swatches.colorOf(context, wallet.id),
                  onTap: () => _openOptions(wallet),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _archive(List<WalletModel> wallets) {
    final swatches = ref.watch(walletSwatchesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Tidak muncul saat mencatat transaksi dan saldonya tidak dihitung di total.',
          style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textSecondary(context)),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final (i, wallet) in wallets.indexed) ...[
                if (i > 0) const Divider(indent: 70, endIndent: 14),
                ArchivedWalletRow(
                  key: ValueKey(wallet.id),
                  wallet: wallet,
                  color: swatches.colorOf(context, wallet.id),
                  onTap: () => _openOptions(wallet),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _empty() => AppCard(
        padding: EdgeInsets.zero,
        child: SizedBox(
          width: double.infinity,
          child: _archived
              ? const EmptyState(
                  icon: Icons.archive_rounded,
                  title: 'Tidak ada dompet di arsip',
                  message: 'Dompet yang kamu arsipkan pindah ke sini.',
                )
              : EmptyState(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'Belum ada dompet aktif',
                  message: 'Buat dompet untuk mulai mencatat uangmu.',
                  actionLabel: 'Tambah Dompet',
                  onAction: _add,
                ),
        ),
      );
}
