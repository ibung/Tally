import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/services/reminder_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/reminders/presentation/providers/reminder_providers.dart';
import 'package:tally/shared/models/reminder_model.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Pengaturan pengingat mencatat.
class ReminderSheet extends ConsumerStatefulWidget {
  const ReminderSheet({super.key});

  static Future<void> show(BuildContext context) =>
      showAppSheet<void>(context, builder: (_) => const ReminderSheet());

  @override
  ConsumerState<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<ReminderSheet> {
  late final AppLifecycleListener _lifecycleListener;

  bool _busy = false;

  /// Pengguna mencoba menyalakan pengingat tapi izinnya ditolak.
  bool _denied = false;

  /// Pengingat menyala, tapi notifikasi diblokir dari pengaturan HP.
  bool _blocked = false;

  bool _isXiaomi = false;

  /// Keterangan setelah salah satu tes dikirim.
  String? _testMessage;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Izin bisa berubah di pengaturan HP selagi sheet ini terbuka.
    _lifecycleListener = AppLifecycleListener(onResume: _refreshPermission);
    _refreshPermission();
    _detectDevice();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _detectDevice() async {
    try {
      final isXiaomi = await ref.read(reminderServiceProvider).isXiaomiDevice();
      if (mounted) setState(() => _isXiaomi = isXiaomi);
    } catch (_) {}
  }

  Future<void> _refreshPermission() async {
    final bool allowed;
    try {
      allowed = await ref.read(reminderServiceProvider).canNotify();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _blocked = !allowed);
    // Baru saja diizinkan lewat pengaturan HP: lanjutkan niat awal menyalakan pengingat.
    if (allowed && _denied) await _setEnabled(true);
  }

  Future<void> _setEnabled(bool enabled) async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _testMessage = null;
      _error = null;
    });
    final applied = await ref.read(reminderSettingsProvider.notifier).setEnabled(enabled);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _denied = !applied;
      if (applied && enabled) _blocked = false;
    });
  }

  Future<void> _sendTest({required bool scheduled}) async {
    final service = ref.read(reminderServiceProvider);
    var sent = false;
    try {
      await (scheduled ? service.scheduleTest() : service.showTest());
      sent = true;
    } catch (e) {
      debugPrint('Notifikasi tes gagal: $e');
    }
    if (!mounted) return;
    setState(() {
      _testMessage = !sent
          ? null
          : scheduled
              ? 'Tes terpasang. Tutup Tally dan tunggu satu menit, notifikasinya harus muncul.'
              : 'Notifikasi tes dikirim. Cek panel notifikasi, ya.';
      _error = sent ? null : 'Notifikasi tes gagal dikirim. Coba lagi sebentar.';
    });
  }

  Future<ReminderTime?> _pickTime(ReminderTime initial) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      helpText: 'Pilih jam pengingat',
      hourLabelText: 'Jam',
      minuteLabelText: 'Menit',
      errorInvalidText: 'Jam tidak valid',
      cancelText: 'Batal',
      confirmText: 'Simpan',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          alwaysUse24HourFormat: true,
          // Pemilih jam Flutter terpotong di mode ketik kalau ukuran font HP di bawah normal.
          textScaler: MediaQuery.textScalerOf(context).clamp(minScaleFactor: 1),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return null;

    final time = ReminderTime(picked.hour, picked.minute);
    final isDuplicate = time != initial && ref.read(reminderSettingsProvider).times.contains(time);
    setState(() => _error = isDuplicate ? 'Jam $time sudah ada di daftar.' : null);
    return isDuplicate ? null : time;
  }

  Future<void> _addTime() async {
    final times = ref.read(reminderSettingsProvider).times;
    // Usulkan jam bawaan, atau satu jam setelah pengingat terakhir.
    final initial = times.contains(ReminderSettings.defaultTime)
        ? ReminderTime((times.last.hour + 1) % 24, times.last.minute)
        : ReminderSettings.defaultTime;
    final time = await _pickTime(initial);
    if (time != null) await ref.read(reminderSettingsProvider.notifier).addTime(time);
  }

  Future<void> _editTime(ReminderTime current) async {
    final time = await _pickTime(current);
    if (time != null) {
      await ref.read(reminderSettingsProvider.notifier).replaceTime(current, time);
    }
  }

  String _status(ReminderSettings settings) {
    if (!settings.enabled) return 'Mati';
    final next = ref.watch(nextReminderProvider);
    if (next == null) return 'Menyala';
    final now = ref.watch(reminderClockProvider)();
    final time = DateFormatter.formatTime(next);
    if (DateUtils.isSameDay(next, now)) return 'Berikutnya hari ini, $time';
    if (DateUtils.isSameDay(next, DateTime(now.year, now.month, now.day + 1))) {
      return 'Berikutnya besok, $time';
    }
    return 'Berikutnya ${DateFormatter.formatFullDay(next)}, $time';
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(reminderSettingsProvider);
    final notifier = ref.read(reminderSettingsProvider.notifier);
    final blocked = settings.enabled && _blocked;
    final canTest = settings.enabled && !blocked;

    return SheetFrame(
      title: 'Pengingat mencatat',
      icon: Icons.notifications_rounded,
      error: _error,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_testMessage case final message?) ...[
            Semantics(liveRegion: true, child: _caption(message)),
            const SizedBox(height: 10),
          ],
          ElevatedButton.icon(
            onPressed: canTest ? () => _sendTest(scheduled: false) : null,
            icon: const Icon(Icons.notifications_active_rounded, size: 20),
            label: const Text('Tes notifikasi'),
          ),
          TextButton.icon(
            onPressed: canTest ? () => _sendTest(scheduled: true) : null,
            icon: const Icon(Icons.timer_outlined, size: 20),
            label: const Text('Tes jadwal 1 menit lagi'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(
            SwitchListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              title: _title('Ingatkan aku mencatat'),
              subtitle: _caption(_status(settings)),
              value: settings.enabled,
              onChanged: _busy ? null : _setEnabled,
            ),
          ),
          if (_denied || blocked) ...[const SizedBox(height: 12), _permissionNotice()],
          const SizedBox(height: 20),
          const FieldLabel('Jam pengingat'),
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final time in settings.times)
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 12, right: 4),
                    leading: IconTile(
                      icon: Icons.schedule_rounded,
                      color: AppTheme.accent(context),
                      size: 36,
                    ),
                    title: Text(
                      '$time',
                      style: AppTheme.amount(
                        18,
                        AppTheme.textPrimary(context),
                        weight: FontWeight.w800,
                      ),
                    ),
                    trailing: settings.times.length > 1
                        ? IconButton(
                            tooltip: 'Hapus jam $time',
                            icon: const Icon(Icons.delete_outline_rounded, size: 20),
                            color: AppTheme.textSecondary(context),
                            onPressed: () => notifier.removeTime(time),
                          )
                        : null,
                    onTap: () => _editTime(time),
                  ),
                if (settings.times.length < ReminderSettings.maxTimes)
                  TextButton.icon(
                    onPressed: _addTime,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Tambah jam'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _card(
            SwitchListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              title: _title('Lewati kalau sudah mencatat'),
              subtitle: _caption(
                'Nggak diingatkan lagi kalau hari ini sudah ada transaksi. '
                'Koreksi saldo nggak dihitung.',
              ),
              value: settings.skipIfRecorded,
              onChanged: notifier.setSkipIfRecorded,
            ),
          ),
          const SizedBox(height: 16),
          _hint(
            _isXiaomi ? Icons.rocket_launch_rounded : Icons.battery_saver_rounded,
            _isXiaomi
                ? 'Di HP Xiaomi, Redmi, dan POCO, pengingat ditahan sistem kalau belum diizinkan. '
                    'Buka info aplikasi, nyalakan Autostart (Mulai otomatis), lalu pilih '
                    'Penghemat baterai: Tanpa pembatasan.'
                : 'Pengingat nggak muncul? Izinkan Tally berjalan di latar belakang lewat '
                    'pengaturan baterai di info aplikasi.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => ref.read(reminderServiceProvider).openAppInfo(),
              child: const Text('Buka info aplikasi'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Widget child) => AppCard(
        color: AppTheme.subtleBg(context),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: child,
      );

  Widget _permissionNotice() => AppCard(
        color: AppTheme.tint(context, AppTheme.error(context)),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _denied
                  ? 'Pengingat belum bisa nyala karena notifikasi Tally belum diizinkan.'
                  : 'Notifikasi Tally dimatikan di pengaturan HP, jadi pengingat nggak akan muncul.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary(context),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => ref.read(reminderServiceProvider).openNotificationSettings(),
              child: const Text('Buka pengaturan notifikasi'),
            ),
          ],
        ),
      );

  Widget _hint(IconData icon, String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppTheme.textSecondary(context)),
          const SizedBox(width: 10),
          Expanded(child: _caption(text)),
        ],
      );

  Widget _title(String text) => Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppTheme.textPrimary(context),
        ),
      );

  Widget _caption(String text) => Text(
        text,
        style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.textSecondary(context)),
      );
}

/// Tombol lonceng di app bar: terisi dan berwarna saat pengingat menyala, garis tepi saat mati.
class ReminderBellButton extends ConsumerWidget {
  const ReminderBellButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(reminderSettingsProvider.select((s) => s.enabled));
    return IconButton(
      tooltip: enabled ? 'Pengingat mencatat (menyala)' : 'Pengingat mencatat (mati)',
      icon: Icon(
        enabled ? Icons.notifications_rounded : Icons.notifications_none_rounded,
        size: 22,
        color: enabled ? AppTheme.accent(context) : AppTheme.textPrimary(context),
      ),
      onPressed: () {
        HapticFeedback.lightImpact();
        ReminderSheet.show(context);
      },
    );
  }
}
