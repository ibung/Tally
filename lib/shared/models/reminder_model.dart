/// Jam pengingat (waktu lokal, 24 jam).
class ReminderTime implements Comparable<ReminderTime> {
  final int hour;
  final int minute;

  const ReminderTime(this.hour, this.minute)
      : assert(hour >= 0 && hour < 24),
        assert(minute >= 0 && minute < 60);

  static final _pattern = RegExp(r'^(\d{1,2}):(\d{2})$');

  /// Membaca "HH:mm"; null kalau bukan jam yang sah.
  static ReminderTime? tryParse(String value) {
    final match = _pattern.firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 23 || minute > 59) return null;
    return ReminderTime(hour, minute);
  }

  /// Jam ini pada tanggal [date], digeser [addDays] hari kalender.
  DateTime on(DateTime date, {int addDays = 0}) =>
      DateTime(date.year, date.month, date.day + addDays, hour, minute);

  @override
  int compareTo(ReminderTime other) =>
      (hour * 60 + minute).compareTo(other.hour * 60 + other.minute);

  @override
  bool operator ==(Object other) =>
      other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  /// 19:30
  @override
  String toString() => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

class ReminderSettings {
  static const int maxTimes = 3;
  static const ReminderTime defaultTime = ReminderTime(19, 30);

  final bool enabled;

  /// 1 sampai [maxTimes] jam, unik dan terurut (lihat [normalizeTimes]).
  final List<ReminderTime> times;

  /// Lewati pengingat hari ini kalau hari ini sudah ada catatan.
  final bool skipIfRecorded;

  const ReminderSettings({
    this.enabled = false,
    this.times = const [defaultTime],
    this.skipIfRecorded = true,
  });

  static List<ReminderTime> normalizeTimes(Iterable<ReminderTime> times) {
    final sorted = times.toSet().toList()..sort();
    if (sorted.isEmpty) return const [defaultTime];
    return List.unmodifiable(sorted.take(maxTimes));
  }

  ReminderSettings copyWith({
    bool? enabled,
    List<ReminderTime>? times,
    bool? skipIfRecorded,
  }) {
    return ReminderSettings(
      enabled: enabled ?? this.enabled,
      times: times ?? this.times,
      skipIfRecorded: skipIfRecorded ?? this.skipIfRecorded,
    );
  }
}

/// Teks pengingat. Tampil di layar kunci, jadi jangan pernah memuat nominal atau saldo.
const List<({String title, String body})> reminderMessages = [
  (title: 'Waktunya catat keuangan', body: 'Ada jajan atau belanja hari ini? Yuk catat sebentar.'),
  (title: 'Hari ini keluar uang apa aja?', body: 'Mumpung masih ingat, catat dulu di Tally.'),
  (title: 'Semenit buat Tally', body: 'Catat transaksi hari ini, habis itu lanjut santai.'),
  (
    title: 'Rekap hari ini, yuk',
    body: 'Parkir, kopi, ongkir: yang kecil-kecil juga boleh dicatat.'
  ),
  (title: 'Halo, Tally di sini', body: 'Ada transaksi hari ini yang mau dicatat?'),
  (title: 'Catat dulu, santai kemudian', body: 'Isi nominal, pilih kategori, beres.'),
  (title: 'Cek dompet sebentar', body: 'Ada yang belum masuk catatan hari ini?'),
  (title: 'Biar besok nggak nebak-nebak', body: 'Tulis pengeluaran hari ini selagi masih ingat.'),
];

/// Satu notifikasi yang harus dijadwalkan.
class PlannedReminder {
  /// Urutan jam di pengaturan (0 sampai [ReminderSettings.maxTimes] - 1).
  final int slot;

  /// Waktu tayang pertama (waktu lokal). Harinya sekaligus menentukan hari pengulangan.
  final DateTime firstFire;

  /// Berulang tiap minggu; false = hanya sekali tayang.
  final bool repeatsWeekly;

  final String title;
  final String body;

  const PlannedReminder({
    required this.slot,
    required this.firstFire,
    required this.repeatsWeekly,
    required this.title,
    required this.body,
  });
}

/// Kapan pengingat jam [time] berikutnya tayang: hari ini kalau jamnya belum lewat dan hari ini
/// tidak dilewati ([skipToday]), selain itu besok.
DateTime nextReminderFire(ReminderTime time, DateTime now, {required bool skipToday}) {
  final today = time.on(now);
  if (!skipToday && today.isAfter(now)) return today;
  return time.on(now, addDays: 1);
}

/// Menyusun jadwal lengkap: tujuh pengingat per jam, satu untuk tiap hari dalam seminggu.
///
/// Kenapa bukan satu notifikasi harian per jam: di Android, plugin mengabaikan tanggal mulai
/// notifikasi berulang dan selalu memakai kecocokan jam terdekat dari sekarang. Pengingat harian
/// yang "mulai besok" akan tetap bunyi hari ini, sehingga lewati-kalau-sudah-mencatat tidak
/// jalan. Dengan pengulangan mingguan, hari ini bisa dilewati tanpa menyentuh enam hari lainnya,
/// dan pengingat tetap jalan walau aplikasi lama tidak dibuka (dengan teks yang berganti).
List<PlannedReminder> planReminders({
  required List<ReminderTime> times,
  required DateTime now,
  required bool skipToday,
}) {
  final plan = <PlannedReminder>[];
  for (var slot = 0; slot < times.length; slot++) {
    final time = times[slot];
    final first = nextReminderFire(time, now, skipToday: skipToday);
    // Jam hari ini masih di depan tapi harus dilewati. Pengulangan mingguan untuk hari ini akan
    // ditarik plugin ke hari ini juga, jadi pasang sekali tayang untuk minggu depan; pembukaan
    // aplikasi berikutnya mengembalikannya jadi berulang.
    final skipsUpcoming = skipToday && time.on(now).isAfter(now);
    for (var day = 0; day < 7; day++) {
      final fire = time.on(first, addDays: day);
      final message = reminderMessages[_messageIndex(fire, slot)];
      plan.add(PlannedReminder(
        slot: slot,
        firstFire: fire,
        repeatsWeekly: !(skipsUpcoming && fire.weekday == now.weekday),
        title: message.title,
        body: message.body,
      ));
    }
  }
  return plan;
}

/// Teks bergilir menurut tanggal: dua hari berurutan, juga dua jam di hari yang sama, tidak
/// pernah memakai teks yang sama.
int _messageIndex(DateTime fire, int slot) {
  final dayNumber = DateTime.utc(fire.year, fire.month, fire.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
  return (dayNumber + slot * 3) % reminderMessages.length;
}
