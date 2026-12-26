import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/router/app_router.dart';
import 'package:tally/core/services/reminder_service.dart';
import 'package:tally/features/reminders/presentation/providers/reminder_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';

/// Menghubungkan notifikasi pengingat dengan aplikasi: menyiapkan layanan saat aplikasi dibuka,
/// menjadwalkan ulang saat aplikasi kembali aktif, dan membuka form catat saat notifikasi diketuk.
class ReminderHost extends ConsumerStatefulWidget {
  final Widget child;

  const ReminderHost({super.key, required this.child});

  @override
  ConsumerState<ReminderHost> createState() => _ReminderHostState();
}

class _ReminderHostState extends ConsumerState<ReminderHost> {
  late final AppLifecycleListener _lifecycleListener;
  bool _openingForm = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () => ref.read(reminderSchedulerProvider).reschedule(),
    );
    _start();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    var launchedFromReminder = false;
    try {
      launchedFromReminder =
          await ref.read(reminderServiceProvider).initialize(onTap: _openTransactionForm);
    } catch (e) {
      debugPrint('Notifikasi gagal disiapkan: $e');
    }
    if (!mounted) return;
    if (launchedFromReminder) _openTransactionForm();
    await ref.read(reminderSchedulerProvider).reschedule();
  }

  /// Membuka Beranda dengan form catat. Kalau splash masih tampil, tunggu sampai selesai.
  void _openTransactionForm() {
    if (!mounted || _openingForm) return;
    _openingForm = true;

    final delegate = ref.read(appRouterProvider).routerDelegate;
    bool ready() => !const {'', '/splash'}.contains(delegate.currentConfiguration.uri.path);
    if (ready()) {
      _showForm(goHome: true);
      return;
    }
    late final VoidCallback listener;
    listener = () {
      if (!ready()) return;
      delegate.removeListener(listener);
      _showForm(goHome: false); // splash sendiri yang menuju Beranda
    };
    delegate.addListener(listener);
  }

  Future<void> _showForm({required bool goHome}) async {
    try {
      // Form sudah terbuka (mungkin sedang diisi): biarkan apa adanya.
      if (!mounted || TransactionFormSheet.isOpen) return;

      final router = ref.read(appRouterProvider);
      if (goHome) router.go('/dashboard');
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      // Tutup sheet atau dialog yang masih menutupi layar, misalnya pengaturan pengingat.
      router.routerDelegate.navigatorKey.currentState?.popUntil((r) => r is! PopupRoute);

      final today = DateTime.now();
      if (!DateUtils.isSameDay(ref.read(selectedTransactionDateProvider), today)) {
        ref.read(selectedTransactionDateProvider.notifier).state = today;
      }

      // Navigator milik tab Beranda, sama seperti tombol Catat, supaya pesan validasi
      // (SnackBar) tetap terlihat di atas form.
      final homeContext = ref.read(homeNavigatorKeyProvider).currentContext;
      if (homeContext == null || !homeContext.mounted) return;
      TransactionFormSheet.show(homeContext);
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _openingForm = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
