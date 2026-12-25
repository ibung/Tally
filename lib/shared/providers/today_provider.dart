import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tanggal hari ini tanpa jam. `TallyApp` memanggil [refresh] lewat tengah malam dan saat
/// aplikasi dibuka dari latar belakang.
class TodayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => _read();

  void refresh() {
    final today = _read();
    if (today != state) state = today;
  }

  static DateTime _read() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }
}

final todayProvider = NotifierProvider<TodayNotifier, DateTime>(TodayNotifier.new);

/// Provider tanggal yang sedang dibuka di layar. Mulai dari hari ini, dan ikut berganti hari
/// selama pengguna tidak sedang membuka tanggal lain.
StateProvider<DateTime> selectedDateProvider() => StateProvider<DateTime>((ref) {
      ref.listen(todayProvider, (previous, today) {
        if (ref.controller.state == previous) ref.controller.state = today;
      });
      return ref.read(todayProvider);
    });
