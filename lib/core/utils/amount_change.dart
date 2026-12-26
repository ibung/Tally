import 'package:tally/shared/models/report_model.dart';

/// Perubahan nominal terhadap periode pembanding. Dipakai layar Laporan dan PDF-nya supaya
/// keduanya selalu menulis angka yang sama.
class AmountChange {
  /// 1 naik, -1 turun, 0 tetap; null kalau tidak bisa dihitung.
  final int? direction;

  /// "12,5%", ">999%", "Tetap", "Baru" (sebelumnya nol), atau "-" (tidak ada pembanding).
  final String label;

  const AmountChange._(this.direction, this.label);

  factory AmountChange.between(int current, int previous) {
    if (current == previous) return const AmountChange._(0, 'Tetap');
    if (previous == 0) return const AmountChange._(null, 'Baru');
    final tenths = ((current - previous).abs() / previous * 1000).round();
    final label = switch (tenths) {
      0 => '<0,1%',
      > 9990 => '>999%',
      _ => '${tenths ~/ 10},${tenths % 10}%',
    };
    return AmountChange._(current > previous ? 1 : -1, label);
  }

  static const none = AmountChange._(null, '-');

  /// "Naik 12,5%"
  String get sentence => switch (direction) {
        1 => 'Naik $label',
        -1 => 'Turun $label',
        _ => label,
      };
}

extension ReportChanges on ReportData {
  /// Tanpa satu pun pemasukan atau pengeluaran di periode sebelumnya, tidak ada yang bisa
  /// dibandingkan. Itu beda dengan kategori yang memang baru dipakai.
  bool get hasPrevious => previousIncome > 0 || previousExpense > 0;

  AmountChange changeOf(int current, int? previous) =>
      hasPrevious ? AmountChange.between(current, previous ?? 0) : AmountChange.none;
}
