import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/app.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/services/reminder_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/reminders/presentation/providers/reminder_providers.dart';
import 'package:tally/features/reminders/presentation/widgets/reminder_sheet.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_sheet.dart';
import 'package:tally/shared/models/reminder_model.dart';
import 'package:tally/shared/repositories/reminder_repository.dart';
import 'package:tally/shared/widgets/main_scaffold.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class FakeReminderService implements ReminderService {
  FakeReminderService({
    this.permission = true,
    this.launchedFromReminder = false,
    this.xiaomi = false,
  });

  bool permission;
  final bool launchedFromReminder;
  final bool xiaomi;

  int permissionRequests = 0;
  int settingsOpened = 0;
  int testsShown = 0;
  int testsScheduled = 0;
  int appInfoOpened = 0;
  VoidCallback? onTap;

  /// Riwayat jadwal yang dipasang, terbaru di akhir.
  final List<({List<PlannedReminder> plan, bool dismissShown})> schedules = [];

  List<PlannedReminder> get plan => schedules.last.plan;
  DateTime get firstFire => plan.map((r) => r.firstFire).reduce((a, b) => a.isBefore(b) ? a : b);

  @override
  Future<bool> initialize({required VoidCallback onTap}) async {
    this.onTap = onTap;
    return launchedFromReminder;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<bool> canNotify() async => permission;

  @override
  Future<void> openNotificationSettings() async => settingsOpened++;

  @override
  Future<void> replaceSchedule(List<PlannedReminder> plan, {bool dismissShown = false}) async {
    await Future<void>.delayed(Duration.zero);
    schedules.add((plan: plan, dismissShown: dismissShown));
  }

  @override
  Future<void> showTest() async => testsShown++;

  @override
  Future<void> scheduleTest() async => testsScheduled++;

  @override
  Future<void> openAppInfo() async => appInfoOpened++;

  @override
  Future<bool> isXiaomiDevice() async => xiaomi;
}

class FakeReminderRepository implements ReminderRepository {
  bool recorded = false;
  int queries = 0;

  @override
  Future<bool> hasRecordOn(DateTime day) async {
    queries++;
    return recorded;
  }
}

void main() {
  // Jumat, 25 Desember 2026
  final evening = DateTime(2026, 12, 25, 18, 0);
  const t1930 = ReminderTime(19, 30);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('nextReminderFire', () {
    test('hari ini kalau jamnya belum lewat, besok kalau sudah', () {
      expect(nextReminderFire(t1930, evening, skipToday: false), DateTime(2026, 12, 25, 19, 30));
      expect(
        nextReminderFire(t1930, DateTime(2026, 12, 25, 19, 31), skipToday: false),
        DateTime(2026, 12, 26, 19, 30),
      );
    });

    test('tepat di jamnya dianggap sudah lewat', () {
      expect(
        nextReminderFire(t1930, DateTime(2026, 12, 25, 19, 30), skipToday: false),
        DateTime(2026, 12, 26, 19, 30),
      );
    });

    test('besok kalau hari ini dilewati, walau jamnya masih di depan', () {
      expect(nextReminderFire(t1930, evening, skipToday: true), DateTime(2026, 12, 26, 19, 30));
    });

    test('batas tengah malam, bulan, dan tahun', () {
      const midnight = ReminderTime(0, 0);
      const lastMinute = ReminderTime(23, 59);
      final newYearsEve = DateTime(2026, 12, 31, 23, 58, 59);

      expect(nextReminderFire(midnight, newYearsEve, skipToday: false), DateTime(2027, 1, 1));
      expect(
        nextReminderFire(lastMinute, newYearsEve, skipToday: false),
        DateTime(2026, 12, 31, 23, 59),
      );
      expect(
        nextReminderFire(lastMinute, newYearsEve, skipToday: true),
        DateTime(2027, 1, 1, 23, 59),
      );
      // Tepat pukul 00:00 harinya sudah berganti: pengingat 00:00 berikutnya besok.
      expect(
        nextReminderFire(midnight, DateTime(2027, 1, 1), skipToday: false),
        DateTime(2027, 1, 2),
      );
      expect(
        nextReminderFire(t1930, DateTime(2028, 2, 28, 20), skipToday: false),
        DateTime(2028, 2, 29, 19, 30),
      );
    });
  });

  group('planReminders', () {
    test('tujuh hari berturut-turut, satu per hari dalam seminggu, semua berulang', () {
      final plan = planReminders(times: [t1930], now: evening, skipToday: false);
      expect(plan.map((r) => r.firstFire), [
        for (var day = 25; day < 32; day++) DateTime(2026, 12, day, 19, 30),
      ]);
      expect(plan.map((r) => r.firstFire.weekday).toSet(), hasLength(7));
      expect(plan.every((r) => r.repeatsWeekly), isTrue);
    });

    test('hari ini dilewati: mulai besok, dan hari yang sama minggu depan sekali tayang', () {
      final plan = planReminders(times: [t1930], now: evening, skipToday: true);
      expect(plan.first.firstFire, DateTime(2026, 12, 26, 19, 30));
      expect(plan.last.firstFire, DateTime(2027, 1, 1, 19, 30));
      // Kalau diulang mingguan, plugin akan menariknya ke malam ini juga.
      expect(plan.where((r) => !r.repeatsWeekly).single.firstFire, plan.last.firstFire);
    });

    test('sudah lewat jamnya: dilewati atau tidak, semuanya berulang mulai besok', () {
      final late = DateTime(2026, 12, 25, 20, 0);
      for (final skip in [true, false]) {
        final plan = planReminders(times: [t1930], now: late, skipToday: skip);
        expect(plan.first.firstFire, DateTime(2026, 12, 26, 19, 30));
        expect(plan.every((r) => r.repeatsWeekly), isTrue);
      }
    });

    test('beberapa jam: masing-masing dihitung sendiri', () {
      final plan = planReminders(
        times: const [ReminderTime(12, 0), t1930],
        now: evening,
        skipToday: false,
      );
      expect(plan, hasLength(14));
      expect(plan.where((r) => r.slot == 0).first.firstFire, DateTime(2026, 12, 26, 12));
      expect(plan.where((r) => r.slot == 1).first.firstFire, DateTime(2026, 12, 25, 19, 30));

      final skipped = planReminders(
        times: const [ReminderTime(12, 0), t1930],
        now: evening,
        skipToday: true,
      );
      // Hanya jam yang masih di depan yang perlu perlakuan khusus.
      expect(skipped.where((r) => !r.repeatsWeekly).single.slot, 1);
      expect(skipped.every((r) => r.firstFire.day != 25), isTrue);
    });

    test('teks berganti tiap hari dan tidak memuat nominal', () {
      final plan = planReminders(
        times: const [ReminderTime(12, 0), t1930, ReminderTime(21, 0)],
        now: evening,
        skipToday: false,
      );
      for (var slot = 0; slot < 3; slot++) {
        final titles = plan.where((r) => r.slot == slot).map((r) => r.title).toList();
        expect(titles.toSet(), hasLength(7));
      }
      for (var day = 0; day < 7; day++) {
        final sameDay = plan.where((r) => r.firstFire.weekday == day + 1).map((r) => r.title);
        expect(sameDay.toSet(), hasLength(3));
      }
      for (final message in reminderMessages) {
        expect('${message.title} ${message.body}', isNot(matches(RegExp(r'\d|Rp|saldo'))));
      }
    });
  });

  test('ReminderTime: membaca dan merapikan daftar jam', () {
    expect(ReminderTime.tryParse('07:05'), const ReminderTime(7, 5));
    expect(ReminderTime.tryParse('7:05').toString(), '07:05');
    for (final bad in ['', '24:00', '12:60', 'abc', '12.30', '-1:00']) {
      expect(ReminderTime.tryParse(bad), isNull, reason: bad);
    }
    expect(ReminderSettings.normalizeTimes(const []), [t1930]);
    expect(
      ReminderSettings.normalizeTimes(const [
        ReminderTime(21, 0),
        ReminderTime(8, 0),
        ReminderTime(21, 0),
        ReminderTime(12, 0),
        ReminderTime(23, 0),
      ]),
      const [ReminderTime(8, 0), ReminderTime(12, 0), ReminderTime(21, 0)],
    );
  });

  test('database zona waktu mengenal zona Indonesia', () {
    tz_data.initializeTimeZones();
    const offsets = {
      'Asia/Jakarta': 7,
      'Asia/Pontianak': 7,
      'Asia/Makassar': 8,
      'Asia/Jayapura': 9,
    };
    offsets.forEach((zone, hours) {
      final date = tz.TZDateTime(tz.getLocation(zone), 2026, 12, 25, 19, 30);
      expect(date.timeZoneOffset.inHours, hours, reason: zone);
    });
  });

  group('ReminderRepository.hasRecordOn', () {
    late Directory tmp;
    final today = DateTime(2026, 12, 25, 18);

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('tally_reminder_');
      await databaseFactory.setDatabasesPath(tmp.path);
    });

    tearDown(() async {
      await DatabaseHelper.instance.closeDatabase();
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> insert(
        {required String localDate, required String createdAt, String? note}) async {
      final db = await DatabaseHelper.instance.database;
      await db.insert('transactions', {
        'id': '$localDate|$createdAt|$note',
        'type': 'expense',
        'amount': 10000,
        'occurred_at': '${localDate}T10:00:00.000',
        'local_date': localDate,
        'note': note,
        'created_at': createdAt,
        'updated_at': createdAt,
      });
    }

    test('kosong atau hanya catatan hari lain: belum', () async {
      expect(await ReminderRepository().hasRecordOn(today), isFalse);
      await insert(localDate: '2026-12-24', createdAt: '2026-12-24T23:59:59.999');
      await insert(localDate: '2026-12-26', createdAt: '2026-12-24T08:00:00.000');
      expect(await ReminderRepository().hasRecordOn(today), isFalse);
    });

    test('bertanggal hari ini: sudah', () async {
      await insert(localDate: '2026-12-25', createdAt: '2026-12-20T08:00:00.000');
      expect(await ReminderRepository().hasRecordOn(today), isTrue);
    });

    test('dibuat hari ini untuk tanggal kemarin: sudah', () async {
      await insert(localDate: '2026-12-24', createdAt: '2026-12-25T00:00:00.000');
      expect(await ReminderRepository().hasRecordOn(today), isTrue);
    });

    test('koreksi saldo tidak dihitung', () async {
      await insert(
          localDate: '2026-12-25', createdAt: '2026-12-25T09:00:00.000', note: 'Koreksi Saldo');
      await insert(
          localDate: '2026-12-25',
          createdAt: '2026-12-25T09:01:00.000',
          note: 'edit: KOREKSI SALDO');
      expect(await ReminderRepository().hasRecordOn(today), isFalse);
      await insert(localDate: '2026-12-25', createdAt: '2026-12-25T09:02:00.000', note: 'kopi');
      expect(await ReminderRepository().hasRecordOn(today), isTrue);
    });
  });

  group('pengaturan dan penjadwalan', () {
    late FakeReminderService service;
    late FakeReminderRepository repository;

    setUp(() {
      service = FakeReminderService();
      repository = FakeReminderRepository();
    });

    ProviderContainer makeContainer() {
      final container = ProviderContainer(overrides: [
        reminderServiceProvider.overrideWithValue(service),
        reminderRepositoryProvider.overrideWithValue(repository),
        reminderClockProvider.overrideWithValue(() => evening),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    Future<ReminderSettings> load(ProviderContainer container) async {
      await container.read(reminderSettingsProvider.notifier).loaded;
      return container.read(reminderSettingsProvider);
    }

    test('bawaan: mati, 19:30, lewati kalau sudah mencatat', () async {
      final settings = await load(makeContainer());
      expect(settings.enabled, isFalse);
      expect(settings.times, [t1930]);
      expect(settings.skipIfRecorded, isTrue);
    });

    test('perubahan tersimpan dan terbaca lagi saat aplikasi dibuka ulang', () async {
      final notifier = makeContainer().read(reminderSettingsProvider.notifier);
      expect(await notifier.setEnabled(true), isTrue);
      await notifier.addTime(const ReminderTime(8, 0));
      await notifier.replaceTime(t1930, const ReminderTime(20, 15));
      await notifier.setSkipIfRecorded(false);

      final reopened = await load(makeContainer());
      expect(reopened.enabled, isTrue);
      expect(reopened.times, const [ReminderTime(8, 0), ReminderTime(20, 15)]);
      expect(reopened.skipIfRecorded, isFalse);
    });

    test('isi pengaturan yang rusak kembali ke jam bawaan', () async {
      SharedPreferences.setMockInitialValues({
        'reminder_times': ['99:99', 'x'],
      });
      expect((await load(makeContainer())).times, [t1930]);
    });

    test('jumlah jam dijaga antara 1 dan 3', () async {
      final container = makeContainer();
      final notifier = container.read(reminderSettingsProvider.notifier);
      await notifier.removeTime(t1930);
      expect(container.read(reminderSettingsProvider).times, [t1930]);
      for (final hour in [8, 12, 21]) {
        await notifier.addTime(ReminderTime(hour, 0));
      }
      expect(container.read(reminderSettingsProvider).times,
          const [ReminderTime(8, 0), ReminderTime(12, 0), t1930]);
    });

    test('izin ditolak: tetap mati dan tidak ada yang dijadwalkan', () async {
      service.permission = false;
      final container = makeContainer();
      expect(await container.read(reminderSettingsProvider.notifier).setEnabled(true), isFalse);
      expect(container.read(reminderSettingsProvider).enabled, isFalse);
      expect(service.schedules, isEmpty);
    });

    test('mencatat memindahkan pengingat ke besok, menghapus mengembalikannya ke hari ini',
        () async {
      final container = makeContainer();
      await container.read(reminderSettingsProvider.notifier).setEnabled(true);
      expect(service.firstFire, DateTime(2026, 12, 25, 19, 30));
      expect(service.schedules.last.dismissShown, isFalse);

      Future<void> dataChanged() async {
        container.read(transactionsVersionProvider.notifier).state++;
        await container.pump();
        await container.read(reminderSchedulerProvider).reschedule();
      }

      repository.recorded = true;
      await dataChanged();
      expect(service.firstFire, DateTime(2026, 12, 26, 19, 30));
      expect(service.schedules.last.dismissShown, isTrue);
      expect(container.read(nextReminderProvider), DateTime(2026, 12, 26, 19, 30));

      repository.recorded = false;
      await dataChanged();
      expect(service.firstFire, DateTime(2026, 12, 25, 19, 30));
    });

    test('perubahan transaksi saja sudah cukup memicu penjadwalan ulang', () async {
      final container = makeContainer();
      await container.read(reminderSettingsProvider.notifier).setEnabled(true);
      final before = service.schedules.length;
      container.read(transactionsVersionProvider.notifier).state++;
      await container.pump();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.schedules.length, before + 1);
    });

    test('tanpa "lewati", catatan hari ini tidak berpengaruh', () async {
      repository.recorded = true;
      final container = makeContainer();
      final notifier = container.read(reminderSettingsProvider.notifier);
      await notifier.setEnabled(true);
      expect(service.firstFire, DateTime(2026, 12, 26, 19, 30));
      await notifier.setSkipIfRecorded(false);
      expect(service.firstFire, DateTime(2026, 12, 25, 19, 30));
      expect(service.schedules.last.dismissShown, isFalse);
    });

    test('dimatikan: jadwal dikosongkan', () async {
      final container = makeContainer();
      final notifier = container.read(reminderSettingsProvider.notifier);
      await notifier.setEnabled(true);
      await notifier.setEnabled(false);
      expect(service.plan, isEmpty);
      expect(container.read(nextReminderProvider), isNull);
    });

    test('panggilan beruntun digabung dan memakai data terbaru', () async {
      final container = makeContainer();
      await container.read(reminderSettingsProvider.notifier).setEnabled(true);
      service.schedules.clear();
      final scheduler = container.read(reminderSchedulerProvider);
      final first = scheduler.reschedule();
      await Future<void>.value();
      repository.recorded = true;
      for (var i = 0; i < 5; i++) {
        unawaited(scheduler.reschedule());
      }
      await first;
      expect(service.schedules.length, lessThanOrEqualTo(2));
      expect(service.firstFire, DateTime(2026, 12, 26, 19, 30));
    });
  });

  group('ReminderSheet', () {
    late FakeReminderService service;

    Future<void> openSheet(
      WidgetTester tester,
      FakeReminderService fake, {
      double textScale = 1,
      bool dark = false,
      Size size = const Size(360, 800),
    }) async {
      service = fake;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          reminderServiceProvider.overrideWithValue(service),
          reminderRepositoryProvider.overrideWithValue(FakeReminderRepository()),
          reminderClockProvider.overrideWithValue(() => evening),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(appBar: AppBar(actions: const [ReminderBellButton()])),
        ),
      ));
      await tester.tap(find.byIcon(Icons.notifications_none_rounded));
      await tester.pumpAndSettle();
    }

    Finder mainSwitch() => find.widgetWithText(SwitchListTile, 'Ingatkan aku mencatat');
    bool isOn(WidgetTester tester) => tester.widget<SwitchListTile>(mainSwitch()).value;

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('membuka sheet tidak meminta izin; menyalakan meminta dan menjadwalkan',
        (tester) async {
      await openSheet(tester, FakeReminderService());
      expect(service.permissionRequests, 0);
      expect(isOn(tester), isFalse);
      final testButton = find.widgetWithText(ElevatedButton, 'Tes notifikasi');
      expect(tester.widget<ElevatedButton>(testButton).onPressed, isNull);

      await tapVisible(tester, mainSwitch());
      expect(service.permissionRequests, 1);
      expect(isOn(tester), isTrue);
      expect(find.text('Berikutnya hari ini, 19:30'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);

      await tapVisible(tester, testButton);
      expect(service.testsShown, 1);
      expect(find.textContaining('Notifikasi tes dikirim'), findsOneWidget);

      await tapVisible(tester, find.text('Tes jadwal 1 menit lagi'));
      expect(service.testsScheduled, 1);
      expect(find.textContaining('tunggu satu menit'), findsOneWidget);
      expect(find.textContaining('Notifikasi tes dikirim'), findsNothing);
    });

    testWidgets('izin ditolak: saklar kembali mati dan sheet menjelaskan', (tester) async {
      await openSheet(tester, FakeReminderService(permission: false));
      expect(find.textContaining('belum diizinkan'), findsNothing);
      await tapVisible(tester, mainSwitch());
      expect(isOn(tester), isFalse);
      expect(find.textContaining('belum diizinkan'), findsOneWidget);

      await tapVisible(tester, find.text('Buka pengaturan notifikasi'));
      expect(service.settingsOpened, 1);

      // Pengguna mengizinkan dari pengaturan HP lalu kembali ke aplikasi.
      service.permission = true;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(isOn(tester), isTrue);
      expect(find.textContaining('belum diizinkan'), findsNothing);
    });

    testWidgets('menyala tapi notifikasi diblokir dari sistem: ada peringatan', (tester) async {
      SharedPreferences.setMockInitialValues({'reminder_enabled': true});
      service = FakeReminderService(permission: false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          reminderServiceProvider.overrideWithValue(service),
          reminderRepositoryProvider.overrideWithValue(FakeReminderRepository()),
        ],
        child: const MaterialApp(home: Scaffold(body: ReminderSheet())),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('dimatikan di pengaturan HP'), findsOneWidget);
    });

    /// Memilih jam di dial 24 jam (0-11 di lingkar luar, 12-23 di lingkar dalam), lalu menitnya.
    Future<void> pickOnDial(WidgetTester tester, {required int hour, int? minute}) async {
      final dial = tester.getRect(find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_DialPainter',
      ));
      Offset at(double turn, double radius) =>
          dial.center +
          Offset(math.sin(turn * 2 * math.pi), -math.cos(turn * 2 * math.pi)) * radius;
      final outer = dial.shortestSide / 2 * 0.85;
      final inner = dial.shortestSide / 2 * 0.5;
      await tester.tapAt(at((hour % 12) / 12, hour < 12 ? outer : inner));
      await tester.pumpAndSettle();
      if (minute != null) {
        await tester.tapAt(at(minute / 60, outer));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
    }

    testWidgets('tambah, ubah, dan hapus jam', (tester) async {
      await openSheet(tester, FakeReminderService());
      expect(find.byTooltip('Hapus jam 19:30'), findsNothing); // jam terakhir

      await tapVisible(tester, find.text('Tambah jam'));
      expect(find.text('Pilih jam pengingat'), findsOneWidget);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('20:30'), findsOneWidget);

      await tapVisible(tester, find.text('Tambah jam'));
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('21:30'), findsOneWidget);
      expect(find.text('Tambah jam'), findsNothing); // sudah tiga

      await tapVisible(tester, find.text('21:30'));
      await pickOnDial(tester, hour: 8, minute: 15);
      expect(find.text('21:30'), findsNothing);
      expect(find.text('08:15'), findsOneWidget);

      await tapVisible(tester, find.byTooltip('Hapus jam 20:30'));
      expect(find.text('20:30'), findsNothing);
      expect(find.text('19:30'), findsOneWidget);
    });

    testWidgets('jam yang sama tidak bisa dipasang dua kali', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reminder_times': ['19:30', '20:30'],
      });
      await openSheet(tester, FakeReminderService());
      await tapVisible(tester, find.text('20:30'));
      await pickOnDial(tester, hour: 19);
      expect(find.text('Jam 19:30 sudah ada di daftar.'), findsOneWidget);
      expect(find.text('20:30'), findsOneWidget);
    });

    testWidgets('petunjuk Autostart hanya di HP Xiaomi', (tester) async {
      await openSheet(tester, FakeReminderService(xiaomi: true));
      expect(find.textContaining('Autostart'), findsOneWidget);
      await tapVisible(tester, find.text('Buka info aplikasi'));
      expect(service.appInfoOpened, 1);
      await tester.pumpWidget(const SizedBox());
      await openSheet(tester, FakeReminderService());
      expect(find.textContaining('Autostart'), findsNothing);
      expect(find.textContaining('latar belakang'), findsOneWidget);
    });

    testWidgets('muat di lebar 360 dengan teks 1,3x, terang dan gelap', (tester) async {
      for (final dark in [false, true]) {
        SharedPreferences.setMockInitialValues({
          'reminder_times': ['08:00', '12:00', '19:30'],
        });
        await openSheet(tester, FakeReminderService(permission: false, xiaomi: true),
            textScale: 1.3, dark: dark);
        await tapVisible(tester, mainSwitch());
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('layar kecil dan teks besar: tiga jam tetap muat dan bisa dipakai', (tester) async {
      for (final scale in [1.0, 1.5, 2.0]) {
        SharedPreferences.setMockInitialValues({
          'reminder_times': ['08:00', '12:00', '19:30'],
        });
        await openSheet(tester, FakeReminderService(xiaomi: true),
            textScale: scale, size: const Size(360, 640));
        await tapVisible(tester, mainSwitch());
        expect(isOn(tester), isTrue);
        await tapVisible(tester, find.text('Tes notifikasi'));
        expect(service.testsShown, 1);
        for (final time in ['08:00', '12:00', '19:30']) {
          await tester.ensureVisible(find.text(time));
          await tester.pumpAndSettle();
          expect(find.text(time).hitTestable(), findsOneWidget, reason: '$time di skala $scale');
        }
        await tapVisible(tester, find.byTooltip('Hapus jam 12:00'));
        expect(find.text('12:00'), findsNothing);
        expect(tester.takeException(), isNull, reason: 'skala $scale');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('ketuk notifikasi', () {
    late Directory tmp;

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('tally_reminder_ui_');
      await databaseFactory.setDatabasesPath(tmp.path);
    });

    tearDown(() async {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> settle(WidgetTester tester, [int ms = 300]) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    void appTest(String name, Future<void> Function(WidgetTester tester) body) {
      testWidgets(name, (tester) async {
        // Seperti main(): database sudah terbuka sebelum aplikasi dijalankan.
        await tester.runAsync(() => DatabaseHelper.instance.database);
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          // Biarkan query yang masih berjalan selesai sebelum database ditutup.
          for (var i = 0; i < 5; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
            await tester.pump();
          }
          await tester.runAsync(() => DatabaseHelper.instance.closeDatabase());
          await tester.pump(const Duration(seconds: 11));
        }
      });
    }

    Future<void> launch(WidgetTester tester, FakeReminderService service) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [reminderServiceProvider.overrideWithValue(service)],
        child: const TallyApp(),
      ));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> finishSplash(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester, 500);
    }

    final form = find.byType(TransactionFormSheet);

    appTest('dibuka dari notifikasi: form muncul sekali, setelah splash', (tester) async {
      final service = FakeReminderService(launchedFromReminder: true);
      await launch(tester, service);
      expect(form, findsNothing, reason: 'splash masih tampil');
      // Ketukan kedua saat splash tidak boleh menumpuk form
      service.onTap!();
      await finishSplash(tester);
      expect(form, findsOneWidget);
      expect(TransactionFormSheet.isOpen, isTrue);

      Navigator.of(tester.element(form)).pop();
      await settle(tester);
      expect(form, findsNothing);
      expect(TransactionFormSheet.isOpen, isFalse);
      expect(find.text('Beranda').hitTestable(), findsOneWidget);
    });

    appTest('buka biasa: form tidak muncul', (tester) async {
      await launch(tester, FakeReminderService());
      await finishSplash(tester);
      expect(form, findsNothing);
    });

    appTest('aplikasi sudah terbuka di tab lain: pindah ke Beranda dan buka form', (tester) async {
      final service = FakeReminderService();
      await launch(tester, service);
      await finishSplash(tester);
      await tester.tap(find.text('Dompet').hitTestable().first);
      await settle(tester);

      service.onTap!();
      service.onTap!();
      await settle(tester);
      expect(form.hitTestable(), findsOneWidget);

      // Ketukan berikutnya saat form terbuka dibiarkan
      await tester.enterText(find.byType(TextFormField).first, '12345');
      service.onTap!();
      await settle(tester);
      expect(form, findsOneWidget);
      expect(find.text('Rp 12.345'), findsWidgets);
    });

    appTest('dari Laporan dengan sheet pengingat terbuka: keduanya ditutup', (tester) async {
      final service = FakeReminderService();
      await launch(tester, service);
      await finishSplash(tester);

      await tester.tap(find.byTooltip('Pengingat mencatat (mati)'));
      await settle(tester);
      expect(find.byType(ReminderSheet), findsOneWidget);
      service.onTap!();
      await settle(tester);
      expect(find.byType(ReminderSheet), findsNothing);
      expect(form, findsOneWidget);
      Navigator.of(tester.element(form)).pop();
      await settle(tester);

      await tester.tap(find.byTooltip('Laporan'));
      await settle(tester, 600);
      expect(find.text('Buat PDF'), findsWidgets);
      service.onTap!();
      await settle(tester);
      expect(find.text('Buat PDF'), findsNothing);
      expect(form.hitTestable(), findsOneWidget);
    });

    appTest('app bar muat di lebar 360 dengan teks 1,3x', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          reminderServiceProvider.overrideWithValue(FakeReminderService()),
          googleUserProvider.overrideWith((ref) => const Stream.empty()),
          cachedGoogleUserProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: GoRouter(
            initialLocation: '/dashboard',
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (_, __) => const MainScaffold(child: SizedBox()),
              ),
            ],
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      final bar = find.byType(AppBar);
      final title = tester.getRect(find.descendant(of: bar, matching: find.byType(FittedBox)));
      final buttons = find.descendant(of: bar, matching: find.byType(IconButton));
      expect(buttons, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        final rect = tester.getRect(buttons.at(i));
        expect(rect.left, greaterThanOrEqualTo(title.right));
        expect(rect.right, lessThanOrEqualTo(360));
        expect(rect.width, greaterThanOrEqualTo(48));
      }
    });
  });
}
