import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/theme_provider.dart';
import 'package:tally/features/reminders/presentation/widgets/reminder_sheet.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/features/sync/presentation/widgets/sync_account_sheet.dart';

typedef _Tab = ({String path, AppSection section, IconData icon, IconData activeIcon, String label});

class MainScaffold extends StatelessWidget {
  final StatefulNavigationShell? navigationShell;
  final Widget? child;

  const MainScaffold({
    super.key,
    this.navigationShell,
    this.child,
  }) : assert(navigationShell != null || child != null);

  static const List<_Tab> _tabs = [
    (
      path: '/dashboard',
      section: AppSection.home,
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Beranda',
    ),
    (
      path: '/history',
      section: AppSection.history,
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
      label: 'Riwayat',
    ),
    (
      path: '/wallets',
      section: AppSection.wallets,
      icon: Icons.account_balance_wallet_outlined,
      activeIcon: Icons.account_balance_wallet_rounded,
      label: 'Dompet',
    ),
    (
      path: '/budgets',
      section: AppSection.budgets,
      icon: Icons.pie_chart_outline_rounded,
      activeIcon: Icons.pie_chart_rounded,
      label: 'Kuota',
    ),
    (
      path: '/categories',
      section: AppSection.categories,
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view_rounded,
      label: 'Kategori',
    ),
  ];

  int _currentIndex(BuildContext context) {
    if (navigationShell != null) return navigationShell!.currentIndex;
    final location = GoRouterState.of(context).matchedLocation;
    final index = _tabs.indexWhere((t) => location.startsWith(t.path));
    return index < 0 ? 0 : index;
  }

  void _open(BuildContext context, int index) {
    if (navigationShell case final shell?) {
      shell.goBranch(index, initialLocation: index == shell.currentIndex);
    } else {
      context.go(_tabs[index].path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = _currentIndex(context);
    final isHome = currentIndex == 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.currentSystemUiStyle(context),
      // Tombol kembali Android dari tab lain menuju Beranda dulu, baru keluar aplikasi.
      child: PopScope(
        canPop: isHome,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _open(context, 0);
        },
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: 20,
            // Mengecil sedikit kalau layar sempit atau teks diperbesar, supaya tombol tetap muat
            title: const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _Brand(),
            ),
            actions: [
              IconButton(
                tooltip: 'Laporan',
                icon: const Icon(Icons.description_outlined, size: 22),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  context.push('/reports');
                },
              ),
              const ReminderBellButton(),
              const _SyncButton(),
              const _ThemeButton(),
              const SizedBox(width: 8),
            ],
          ),
          // Navigator tiap tab melapor "tidak ada yang bisa ditutup". Di tab lain laporan itu
          // ditahan, karena Android akan langsung menutup aplikasi tanpa bertanya ke PopScope.
          body: NotificationListener<NavigationNotification>(
            onNotification: (n) => !isHome && !n.canHandlePop,
            child: navigationShell ?? child!,
          ),
          bottomNavigationBar: NavigationBar(
            height: 68,
            elevation: 0,
            backgroundColor: AppTheme.cardBg(context),
            selectedIndex: currentIndex,
            onDestinationSelected: (i) => _open(context, i),
            destinations: [for (final tab in _tabs) _TabDestination(tab)],
          ),
        ),
      ),
    );
  }
}

/// Satu tab, dengan warna bagiannya sendiri saat aktif.
class _TabDestination extends StatelessWidget {
  final _Tab tab;

  const _TabDestination(this.tab);

  @override
  Widget build(BuildContext context) {
    final active = tab.section.accent(Theme.of(context).brightness);
    final calm = AppTheme.textSecondary(context);
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        indicatorColor: AppTheme.tint(context, active),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? active : calm,
            overflow: TextOverflow.ellipsis,
          );
        }),
      ),
      child: NavigationDestination(
        icon: Icon(tab.icon, color: calm),
        selectedIcon: Icon(tab.activeIcon, color: active),
        label: tab.label,
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: AppSection.home.gradient,
              ),
            ),
            // Gambar logonya punya ruang kosong lebar di sekeliling turus.
            child: Transform.scale(
              scale: 1.3,
              child: Image.asset(
                'assets/icons/tallyAppIconForeground.png',
                cacheWidth: 180,
                color: AppTheme.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'Tally',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: AppTheme.textPrimary(context),
            ),
          ),
        ],
      );
}

class _SyncButton extends ConsumerWidget {
  const _SyncButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final online = ref.watch(isOnlineProvider);
    final loggedIn = ref.watch(googleUserProvider).valueOrNull != null ||
        ref.watch(cachedGoogleUserProvider).valueOrNull?['email'] != null;

    // Titik hijau hanya kalau semua data benar-benar sudah tersimpan di cloud.
    final (icon, dot, status) = switch (sync) {
      _ when !loggedIn => (Icons.cloud_queue_rounded, null, 'belum aktif'),
      SyncState(needsAccountChoice: true) => (
          Icons.cloud_queue_rounded,
          AppTheme.warning(context),
          'menunggu pilihanmu',
        ),
      SyncState(needsReconnect: true) => (
          Icons.cloud_off_rounded,
          AppTheme.error(context),
          'perlu login ulang',
        ),
      SyncState(error: _?) => (Icons.cloud_off_rounded, AppTheme.error(context), 'gagal'),
      _ when !online => (
          Icons.cloud_off_rounded,
          AppTheme.warning(context),
          'offline, data tersimpan di HP',
        ),
      SyncState(hasPending: true) => (
          Icons.cloud_upload_rounded,
          AppTheme.warning(context),
          'ada yang belum dicadangkan',
        ),
      _ => (Icons.cloud_done_rounded, AppTheme.income(context), 'aktif'),
    };

    return IconButton(
      tooltip: 'Cadangan & sinkronisasi (${sync.isSyncing ? 'sedang berjalan' : status})',
      icon: sync.isSyncing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Badge(
              isLabelVisible: dot != null,
              smallSize: 8,
              backgroundColor: dot,
              child: Icon(icon, size: 22),
            ),
      onPressed: () {
        HapticFeedback.lightImpact();
        SyncAccountSheet.show(context);
      },
    );
  }
}

class _ThemeButton extends ConsumerWidget {
  const _ThemeButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = AppTheme.isDark(context);
    return IconButton(
      tooltip: isDark ? 'Beralih ke Mode Terang' : 'Beralih ke Mode Gelap',
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Icon(
          isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
          key: ValueKey(isDark),
          size: 22,
        ),
      ),
      onPressed: () {
        HapticFeedback.lightImpact();
        ref.read(themeModeProvider.notifier).toggle();
      },
    );
  }
}
