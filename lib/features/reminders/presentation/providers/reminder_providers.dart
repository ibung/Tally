import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tally/core/services/reminder_service.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/reminder_model.dart';
import 'package:tally/shared/repositories/reminder_repository.dart';

final reminderRepositoryProvider = Provider<ReminderRepository>((ref) {
  return ReminderRepository();
});

/// Sumber waktu "sekarang" untuk pengingat (bisa diganti di test)
final reminderClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Pengingat terdekat yang sedang terjadwal; null kalau pengingat mati
final nextReminderProvider = StateProvider<DateTime?>((ref) => null);

class ReminderSettingsNotifier extends Notifier<ReminderSettings> {
  static const _enabledKey = 'reminder_enabled';
  static const _timesKey = 'reminder_times';
  static const _skipKey = 'reminder_skip_if_recorded';

  bool _disposed = false;

  /// Selesai setelah pengaturan tersimpan dimuat.
  late Future<void> loaded;

  @override
  ReminderSettings build() {
    ref.onDispose(() => _disposed = true);
    loaded = _load();
    return const ReminderSettings();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final times = (prefs.getStringList(_timesKey) ?? const [])
          .map(ReminderTime.tryParse)
          .whereType<ReminderTime>();
      if (_disposed) return;
      state = ReminderSettings(
        enabled: prefs.getBool(_enabledKey) ?? false,
        times: ReminderSettings.normalizeTimes(times),
        skipIfRecorded: prefs.getBool(_skipKey) ?? true,
      );
    } catch (_) {}
  }

  /// Menyalakan atau mematikan pengingat. Menyalakan meminta izin notifikasi lebih dulu;
  /// kalau ditolak, pengaturan tidak berubah dan hasilnya false.
  Future<bool> setEnabled(bool enabled) async {
    await loaded;
    if (enabled) {
      try {
        if (!await ref.read(reminderServiceProvider).requestPermission()) return false;
      } catch (e) {
        debugPrint('Izin notifikasi gagal diminta: $e');
        return false;
      }
    }
    await _update(state.copyWith(enabled: enabled));
    return true;
  }

  Future<void> setSkipIfRecorded(bool skip) async {
    await loaded;
    await _update(state.copyWith(skipIfRecorded: skip));
  }

  Future<void> addTime(ReminderTime time) async {
    await loaded;
    if (state.times.length >= ReminderSettings.maxTimes) return;
    await _setTimes([...state.times, time]);
  }

  Future<void> replaceTime(ReminderTime from, ReminderTime to) async {
    await loaded;
    await _setTimes([for (final time in state.times) time == from ? to : time]);
  }

  /// Menghapus satu jam; jam terakhir tidak bisa dihapus.
  Future<void> removeTime(ReminderTime time) async {
    await loaded;
    if (state.times.length <= 1) return;
    await _setTimes(state.times.where((t) => t != time));
  }

  Future<void> _setTimes(Iterable<ReminderTime> times) =>
      _update(state.copyWith(times: ReminderSettings.normalizeTimes(times)));

  Future<void> _update(ReminderSettings next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, next.enabled);
      await prefs.setStringList(_timesKey, [for (final time in next.times) '$time']);
      await prefs.setBool(_skipKey, next.skipIfRecorded);
    } catch (_) {}
    if (_disposed) return;
    await ref.read(reminderSchedulerProvider).reschedule();
  }
}

final reminderSettingsProvider =
    NotifierProvider<ReminderSettingsNotifier, ReminderSettings>(ReminderSettingsNotifier.new);

/// Menjaga jadwal notifikasi tetap cocok dengan pengaturan dan catatan hari ini.
///
/// Semua perubahan transaksi (catat, ubah, hapus, koreksi saldo, sinkronisasi) menaikkan
/// [transactionsVersionProvider], jadi cukup didengarkan di sini. Pembukaan dan kembalinya
/// aplikasi ditangani ReminderHost.
final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) {
  final scheduler = ReminderScheduler(ref);
  ref.listen(transactionsVersionProvider, (_, __) => scheduler.reschedule());
  ref.onDispose(() => scheduler._disposed = true);
  return scheduler;
});

class ReminderScheduler {
  final Ref _ref;
  Future<void>? _running;
  bool _dirty = false;
  bool _disposed = false;

  ReminderScheduler(this._ref);

  /// Menghitung ulang dan memasang jadwal. Panggilan yang datang saat proses masih berjalan
  /// digabung menjadi satu putaran tambahan, jadi jadwal terakhir selalu memakai data terbaru.
  Future<void> reschedule() {
    _dirty = true;
    return _running ??= _run();
  }

  Future<void> _run() async {
    while (_dirty && !_disposed) {
      _dirty = false;
      try {
        await _apply();
      } catch (e) {
        debugPrint('Pengingat gagal dijadwalkan: $e');
      }
    }
    _running = null;
  }

  Future<void> _apply() async {
    await _ref.read(reminderSettingsProvider.notifier).loaded;
    if (_disposed) return;

    final service = _ref.read(reminderServiceProvider);
    final settings = _ref.read(reminderSettingsProvider);
    if (!settings.enabled) {
      await service.replaceSchedule(const []);
      if (!_disposed) _ref.read(nextReminderProvider.notifier).state = null;
      return;
    }

    final now = _ref.read(reminderClockProvider)();
    final skipToday = settings.skipIfRecorded && await _hasRecordOn(now);
    if (_disposed) return;

    final plan = planReminders(times: settings.times, now: now, skipToday: skipToday);
    await service.replaceSchedule(plan, dismissShown: skipToday);
    if (_disposed) return;
    _ref.read(nextReminderProvider.notifier).state =
        plan.map((reminder) => reminder.firstFire).reduce((a, b) => a.isBefore(b) ? a : b);
  }

  Future<bool> _hasRecordOn(DateTime day) async {
    try {
      return await _ref.read(reminderRepositoryProvider).hasRecordOn(day);
    } catch (_) {
      return false; // lebih baik mengingatkan daripada diam
    }
  }
}
