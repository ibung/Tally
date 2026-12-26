import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/router/app_router.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/theme_provider.dart';
import 'package:tally/core/services/drive_sync_service.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/features/reminders/presentation/widgets/reminder_host.dart';

class TallyApp extends ConsumerStatefulWidget {
  const TallyApp({super.key});

  @override
  ConsumerState<TallyApp> createState() => _TallyAppState();
}

class _TallyAppState extends ConsumerState<TallyApp> {
  late final AppLifecycleListener _lifecycleListener;
  Timer? _midnightTimer;

  @override
  void initState() {
    super.initState();
    _scheduleMidnight();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        _refreshToday();
        DriveSyncService.instance.triggerBackgroundSync(immediate: true);
        DriveSyncService.instance.startPeriodicSync();
      },
      onHide: () {
        DriveSyncService.instance.triggerBackgroundSync(immediate: true);
        DriveSyncService.instance.stopPeriodicSync();
      },
    );
  }

  /// Aplikasi yang dibiarkan terbuka lewat tengah malam harus ikut berganti hari.
  void _scheduleMidnight() {
    final now = DateTime.now();
    _midnightTimer?.cancel();
    _midnightTimer = Timer(DateTime(now.year, now.month, now.day + 1).difference(now), _refreshToday);
  }

  void _refreshToday() {
    ref.read(todayProvider.notifier).refresh();
    _scheduleMidnight();
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    DriveSyncService.instance.stopPeriodicSync();
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'Tally',
      locale: const Locale('id'),
      supportedLocales: const [Locale('id')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) => ReminderHost(child: child!),
    );
  }
}
