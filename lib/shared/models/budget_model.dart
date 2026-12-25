import 'dart:math' as math;

import 'package:tally/core/utils/formatters.dart';

enum BudgetPeriod {
  daily('daily', 'Harian', '/ hari'),
  monthly('monthly', 'Bulanan', '/ bulan');

  final String value;
  final String label;
  final String rateLabel;

  const BudgetPeriod(this.value, this.label, this.rateLabel);

  /// Periode lama 'weekly' & 'custom' sudah dikonversi menjadi harian oleh
  /// DatabaseHelper saat database dibuka, jadi selain bulanan dibaca sebagai harian.
  static BudgetPeriod fromString(String? val) {
    if (val == 'monthly' || val == 'bulanan') return BudgetPeriod.monthly;
    return BudgetPeriod.daily;
  }
}

class DailyBudgetModel {
  final String id;
  final String name;
  final int dailyLimit;
  final String startDate; // YYYY-MM-DD (Siklus aktif)
  final String? endDate; // YYYY-MM-DD (Siklus aktif), nullable
  final String? baseStartDate; // Inception start date (di database)
  final String? baseEndDate; // Inception end date (di database)
  final BudgetPeriod period;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  // Joined / calculated fields (penggunaan pada periode/tanggal lokal tertentu)
  final int spent;

  /// Total pengeluaran kuota ini selama bulan kalender dari tanggal acuan.
  final int monthSpent;

  /// Jatah harian yang sudah terpakai sejak tanggal acuan s/d akhir bulan.
  final int usedAhead;

  const DailyBudgetModel({
    required this.id,
    required this.name,
    required this.dailyLimit,
    required this.startDate,
    this.endDate,
    this.baseStartDate,
    this.baseEndDate,
    this.period = BudgetPeriod.daily,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
    this.spent = 0,
    this.monthSpent = 0,
    this.usedAhead = 0,
  });

  int get limit => dailyLimit;
  int get remaining => dailyLimit - spent;
  double get percentage => dailyLimit > 0 ? (spent / dailyLimit).clamp(0.0, 1.0) : 0;
  bool get isOverBudget => spent > dailyLimit;

  bool get isDaily => period == BudgetPeriod.daily;
  bool get isMonthly => period == BudgetPeriod.monthly;

  /// Rencana kuota untuk bulan kalender [month] (tanggal 1 s/d akhir bulan).
  /// - Harian: limit x jumlah hari aktif di bulan tsb (dihitung sejak tanggal mulai kuota).
  /// - Bulanan: limit x 1.
  /// Kuota yang mulai setelah bulan tsb berakhir bernilai 0.
  int planForMonth(DateTime month) {
    final monthStart = DateTime(month.year, month.month, 1);
    final monthEnd = DateTime(month.year, month.month + 1, 0);
    final base = DateTime.tryParse(baseStartDate ?? startDate);
    final start = base == null ? monthStart : DateTime(base.year, base.month, base.day);
    if (start.isAfter(monthEnd)) return 0;

    switch (period) {
      case BudgetPeriod.monthly:
        return dailyLimit;
      case BudgetPeriod.daily:
        final from = start.isAfter(monthStart) ? start : monthStart;
        final days = monthEnd.day - from.day + 1;
        return dailyLimit * days;
    }
  }

  /// Bagian rencana yang masih akan dipakai mulai [today] s/d akhir bulannya. Jatah hari yang
  /// sudah lewat tidak dihitung lagi, dan hasilnya tidak pernah melebihi sisa rencana bulan itu.
  int pendingFrom(DateTime today) {
    final planLeft = math.max(0, planForMonth(today) - monthSpent);
    if (isMonthly) return planLeft;

    final day = DateTime(today.year, today.month, today.day);
    final base = DateTime.tryParse(baseStartDate ?? startDate);
    final from = base != null && base.isAfter(day) ? base : day;
    final daysLeft = DateTime(today.year, today.month + 1, 0).day - from.day + 1;
    return math.min(planLeft, math.max(0, dailyLimit * daysLeft - usedAhead));
  }

  DailyBudgetModel copyWith({
    String? id,
    String? name,
    int? dailyLimit,
    String? startDate,
    String? endDate,
    String? baseStartDate,
    String? baseEndDate,
    BudgetPeriod? period,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? spent,
    int? monthSpent,
    int? usedAhead,
  }) {
    return DailyBudgetModel(
      id: id ?? this.id,
      name: name ?? this.name,
      dailyLimit: dailyLimit ?? this.dailyLimit,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      baseStartDate: baseStartDate ?? this.baseStartDate,
      baseEndDate: baseEndDate ?? this.baseEndDate,
      period: period ?? this.period,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      spent: spent ?? this.spent,
      monthSpent: monthSpent ?? this.monthSpent,
      usedAhead: usedAhead ?? this.usedAhead,
    );
  }

  /// Siklus aktif kuota pada [targetDate]. Harian: hari itu saja. Bulanan: selalu tanggal 1 s/d
  /// akhir bulan, kapan pun kuotanya dibuat.
  static ({DateTime startDate, DateTime? endDate}) calculateActiveCycle({
    required BudgetPeriod period,
    required DateTime targetDate,
  }) =>
      switch (period) {
        BudgetPeriod.daily => (
            startDate: DateTime(targetDate.year, targetDate.month, targetDate.day),
            endDate: null,
          ),
        BudgetPeriod.monthly => (
            startDate: DateTime(targetDate.year, targetDate.month, 1),
            endDate: DateTime(targetDate.year, targetDate.month + 1, 0),
          ),
      };

  factory DailyBudgetModel.fromMap(
    Map<String, dynamic> map, {
    int? calculatedSpent,
    DateTime? forDate,
  }) {
    final rawStart = map['start_date'] as String;
    final rawEnd = map['end_date'] as String?;
    final period = BudgetPeriod.fromString(map['period'] as String?);

    String effectiveStart = rawStart;
    String? effectiveEnd = rawEnd;

    if (forDate != null) {
      final cycle = calculateActiveCycle(period: period, targetDate: forDate);
      effectiveStart = DateFormatter.toLocalDate(cycle.startDate);
      effectiveEnd = cycle.endDate == null ? null : DateFormatter.toLocalDate(cycle.endDate!);
    }

    return DailyBudgetModel(
      id: map['id'] as String,
      name: map['name'] as String,
      dailyLimit: (map['daily_limit'] as num).toInt(),
      startDate: effectiveStart,
      endDate: effectiveEnd,
      baseStartDate: rawStart,
      baseEndDate: rawEnd,
      period: period,
      isActive: (map['is_active'] as int?) != 0,
      createdAt: DateTime.parse(map['created_at'] as String).toLocal(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toLocal(),
      spent: calculatedSpent ?? (map['spent'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'daily_limit': dailyLimit,
      'start_date': baseStartDate ?? startDate,
      'end_date': baseEndDate ?? endDate,
      'period': period.value,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}

typedef BudgetModel = DailyBudgetModel;
