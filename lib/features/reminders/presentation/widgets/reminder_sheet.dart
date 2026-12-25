import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/services/reminder_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/reminders/presentation/providers/reminder_providers.dart';
import 'package:tally/shared/models/reminder_model.dart';

/// Pengaturan pengingat mencatat
class ReminderSheet extends ConsumerStatefulWidget {
  const ReminderSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ReminderSheet(),
    );
  }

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
  String? _message;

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
      _message = null;
    });
    final applied = await ref.read(reminderSettingsProvider.notifier).setEnabled(enabled);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _denied = !applied;
      if (applied && enabled) _blocked = false;
    });
  }

  Future<void> _sendTest() async {
    String message;
    try {
      await ref.read(reminderServiceProvider).showTest();
      message = 'Notifikasi tes dikirim. Cek panel notifikasi, ya.';
    } catch (e) {
      debugPrint('Notifikasi tes gagal: $e');
      message = 'Notifikasi tes gagal dikirim. Coba lagi sebentar.';
    }
    if (mounted) setState(() => _message = message);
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
    setState(() => _message = isDuplicate ? 'Jam $time sudah ada di daftar.' : null);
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

    return Material(
      color: AppTheme.cardBg(context),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(Icons.notifications_rounded, size: 24, color: AppTheme.textPrimary(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pengingat Mencatat',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary(context),
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                  color: AppTheme.textSecondary(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: _title('Ingatkan aku mencatat'),
              subtitle: _caption(_status(settings)),
              value: settings.enabled,
              onChanged: _busy ? null : _setEnabled,
            ),
            if (_denied || blocked) ...[
              const SizedBox(height: 4),
              _buildPermissionNotice(),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
            _caption('Jam pengingat'),
            for (final time in settings.times)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.schedule_rounded, color: AppTheme.textPrimary(context)),
                title: Text(
                  '$time',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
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
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addTime,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Tambah jam'),
                ),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: _title('Lewati kalau sudah mencatat'),
              subtitle: _caption(
                'Nggak diingatkan lagi kalau hari ini sudah ada transaksi. '
                'Koreksi saldo nggak dihitung.',
              ),
              value: settings.skipIfRecorded,
              onChanged: notifier.setSkipIfRecorded,
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: settings.enabled && !blocked ? _sendTest : null,
              icon: const Icon(Icons.notifications_active_outlined, size: 20),
              label: const Text('Tes notifikasi'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 10),
              Semantics(liveRegion: true, child: _caption(_message!)),
            ],
            const SizedBox(height: 14),
            _caption(
              _isXiaomi
                  ? 'Di HP Xiaomi, Redmi, dan POCO, pengingat bisa tertahan sistem. Buka info '
                      'aplikasi Tally di Pengaturan, lalu nyalakan Autostart (Mulai otomatis).'
                  : 'Pengingat nggak muncul? Izinkan Tally berjalan di latar belakang lewat '
                      'pengaturan baterai HP.',
            ),
            const SizedBox(height: 6),
            _caption('Demi hemat baterai, pengingat bisa muncul agak lewat dari jamnya.'),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionNotice() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.subtleBg(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.error(context).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _denied
                ? 'Pengingat belum bisa nyala karena notifikasi Tally belum diizinkan.'
                : 'Notifikasi Tally dimatikan di pengaturan HP, jadi pengingat nggak akan muncul.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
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
  }

  Widget _title(String text) => Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPrimary(context),
        ),
      );

  Widget _caption(String text) => Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textSecondary(context)),
      );
}

/// Tombol lonceng di app bar: terisi saat pengingat menyala, garis tepi saat mati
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
        color: AppTheme.textPrimary(context),
      ),
      onPressed: () {
        HapticFeedback.lightImpact();
        ReminderSheet.show(context);
      },
    );
  }
}
