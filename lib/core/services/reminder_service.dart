import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/shared/models/reminder_model.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Notifikasi pengingat mencatat. Hanya aktif di Android; di platform lain dan saat
/// `flutter test` dipakai [NoopReminderService] kecuali di-override.
final reminderServiceProvider = Provider<ReminderService>((ref) {
  if (!kIsWeb && Platform.isAndroid) return LocalReminderService();
  return const NoopReminderService();
});

abstract interface class ReminderService {
  /// Menyiapkan notifikasi dan mendaftarkan [onTap] (notifikasi atau tombolnya diketuk saat
  /// aplikasi berjalan). Mengembalikan true kalau aplikasi justru dibuka dari notifikasi.
  Future<bool> initialize({required VoidCallback onTap});

  /// Meminta izin notifikasi (Android 13+). True kalau notifikasi boleh tampil.
  Future<bool> requestPermission();

  /// Apakah notifikasi pengingat boleh tampil saat ini.
  Future<bool> canNotify();

  Future<void> openNotificationSettings();

  /// Mengganti seluruh jadwal dengan [plan]; daftar kosong mematikan semua pengingat.
  /// [dismissShown] juga menutup pengingat yang sedang tampil di panel notifikasi.
  Future<void> replaceSchedule(List<PlannedReminder> plan, {bool dismissShown = false});

  Future<void> showTest();

  /// Memasang notifikasi tes satu menit lagi lewat alarm, jalur yang sama dengan pengingat asli.
  Future<void> scheduleTest();

  /// Membuka info aplikasi di pengaturan HP (di Xiaomi: Autostart dan penghemat baterai).
  Future<void> openAppInfo();

  /// Merek HP yang menahan alarm latar belakang sampai Autostart diizinkan.
  Future<bool> isXiaomiDevice();
}

class NoopReminderService implements ReminderService {
  const NoopReminderService();

  @override
  Future<bool> initialize({required VoidCallback onTap}) async => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<bool> canNotify() async => true;
  @override
  Future<void> openNotificationSettings() async {}
  @override
  Future<void> replaceSchedule(List<PlannedReminder> plan, {bool dismissShown = false}) async {}
  @override
  Future<void> showTest() async {}
  @override
  Future<void> scheduleTest() async {}
  @override
  Future<void> openAppInfo() async {}
  @override
  Future<bool> isXiaomiDevice() async => false;
}

class LocalReminderService implements ReminderService {
  static const _device = MethodChannel('com.example.tally/device');

  static const _channelId = 'record_reminder';
  static const _channelName = 'Pengingat mencatat';

  // Satu id per jam per hari: _baseId + slot * 10 + weekday (1..7).
  static const _baseId = 7300;
  static const _testId = 7399;
  static const _scheduledTestId = 7400;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Pengingat harian untuk mencatat transaksi',
      icon: 'ic_stat_tally',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      // Teksnya tidak memuat data keuangan, jadi aman terbaca di layar kunci.
      visibility: NotificationVisibility.public,
      actions: [
        AndroidNotificationAction('record_now', 'Catat sekarang', showsUserInterface: true),
      ],
    ),
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _timeZonesLoaded = false;

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  static int _idFor(PlannedReminder reminder) =>
      _baseId + reminder.slot * 10 + reminder.firstFire.weekday;

  static bool _isReminderId(int? id) => id != null && id >= _baseId && id < _testId;

  @override
  Future<bool> initialize({required VoidCallback onTap}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_tally'),
      ),
      onDidReceiveNotificationResponse: (_) => onTap(),
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    final granted = await _android.requestNotificationsPermission() ?? false;
    // Izin bisa sudah ada tapi channel-nya dimatikan dari pengaturan sistem.
    return granted && await canNotify();
  }

  @override
  Future<bool> canNotify() async {
    if (!(await _android.areNotificationsEnabled() ?? false)) return false;
    final channels = await _android.getNotificationChannels() ?? const [];
    return !channels.any((c) => c.id == _channelId && c.importance == Importance.none);
  }

  @override
  Future<void> openNotificationSettings() => _android.openAppNotificationSettings();

  @override
  Future<void> replaceSchedule(List<PlannedReminder> plan, {bool dismissShown = false}) async {
    if (dismissShown) {
      for (final shown in await _plugin.getActiveNotifications()) {
        if (_isReminderId(shown.id)) await _plugin.cancel(id: shown.id!);
      }
    }

    if (plan.isNotEmpty) {
      // Zona waktu dibaca ulang tiap kali supaya pindah zona ikut terpakai.
      final location = await _deviceLocation();
      final mode = await _scheduleMode();
      for (final reminder in plan) {
        final at = reminder.firstFire;
        await _plugin.zonedSchedule(
          id: _idFor(reminder),
          title: reminder.title,
          body: reminder.body,
          scheduledDate: location == null
              ? tz.TZDateTime.from(at, tz.UTC)
              : tz.TZDateTime(location, at.year, at.month, at.day, at.hour, at.minute),
          notificationDetails: _details,
          androidScheduleMode: mode,
          matchDateTimeComponents:
              reminder.repeatsWeekly ? DateTimeComponents.dayOfWeekAndTime : null,
        );
      }
    }

    // Sisa jadwal lama dibuang terakhir: kalau proses keburu dimatikan di tengah jalan,
    // pengingat tidak pernah hilang semua.
    final keep = plan.map(_idFor).toSet();
    for (final pending in await _plugin.pendingNotificationRequests()) {
      if (_isReminderId(pending.id) && !keep.contains(pending.id)) {
        await _plugin.cancel(id: pending.id);
      }
    }
  }

  @override
  Future<void> showTest() {
    return _plugin.show(
      id: _testId,
      title: 'Notifikasi Tally jalan',
      body: 'Pengingatmu nanti muncul seperti ini.',
      notificationDetails: _details,
    );
  }

  @override
  Future<void> scheduleTest() async {
    await _plugin.zonedSchedule(
      id: _scheduledTestId,
      title: 'Jadwal Tally jalan',
      body: 'Pengingatmu bakal muncul tepat di jamnya.',
      scheduledDate: tz.TZDateTime.now(tz.UTC).add(const Duration(minutes: 1)),
      notificationDetails: _details,
      androidScheduleMode: await _scheduleMode(),
    );
  }

  @override
  Future<void> openAppInfo() => _device.invokeMethod<void>('openAppInfo');

  /// Alarm presisi, atau alarm biasa kalau izinnya dicabut (hanya bisa di Android 12).
  ///
  /// Alarm biasa boleh ditunda sistem. Kalau aplikasi dibuka saat alarmnya masih tertunda,
  /// penjadwalan ulang menganggap jamnya sudah lewat dan pengingat hari itu hilang.
  Future<AndroidScheduleMode> _scheduleMode() async =>
      await _android.canScheduleExactNotifications() ?? false
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;

  @override
  Future<bool> isXiaomiDevice() async {
    // Redmi dan POCO juga melaporkan "Xiaomi" sebagai pabrikan.
    final manufacturer = await _device.invokeMethod<String>('getManufacturer') ?? '';
    return manufacturer.toLowerCase() == 'xiaomi';
  }

  /// Zona waktu HP, atau null kalau tidak dikenal database zona waktu.
  Future<tz.Location?> _deviceLocation() async {
    if (!_timeZonesLoaded) {
      tz_data.initializeTimeZones();
      _timeZonesLoaded = true;
    }
    try {
      final id = await _device.invokeMethod<String>('getTimeZoneId');
      return tz.getLocation(id!);
    } catch (_) {
      return null;
    }
  }
}
