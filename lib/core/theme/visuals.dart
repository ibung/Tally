import 'package:flutter/material.dart';

/// Tebakan ikon & warna awal dari jenis atau nama. Hanya untuk tampilan.
class Visuals {
  Visuals._();

  static const _categoryByIcon = {
    'food': 'orange',
    'transport': 'cobalt',
    'shopping': 'magenta',
    'bill': 'amber',
    'entertainment': 'violet',
    'health': 'rose',
    'education': 'cyan',
    'salary': 'emerald',
    'freelance': 'indigo',
    'investment': 'teal',
    'gift': 'coral',
    'fitness': 'lime',
    'travel': 'sky',
    'home': 'brown',
    'pets': 'gold',
    'coffee': 'brown',
    'savings': 'sage',
  };

  static String? categorySwatch(String? iconKey) => _categoryByIcon[iconKey];

  static const _walletByName = {
    'gopay': 'cyan',
    'dana': 'sky',
    'ovo': 'violet',
    'shopee': 'orange',
    'linkaja': 'rose',
    'blu': 'sky',
    'mandiri': 'amber',
    'bca': 'cobalt',
    'bri': 'indigo',
    'bni': 'teal',
    'bsi': 'emerald',
    'jago': 'orange',
    'jenius': 'cyan',
    'seabank': 'coral',
    'permata': 'lime',
    'cimb': 'coral',
  };

  static const _walletByType = {
    'cash': 'emerald',
    'bank': 'cobalt',
    'e-wallet': 'violet',
    'other': 'amber',
  };

  static String? walletSwatch(String name, String type) {
    final lower = name.toLowerCase();
    for (final e in _walletByName.entries) {
      if (RegExp('\\b${e.key}').hasMatch(lower)) return e.value;
    }
    return _walletByType[type];
  }

  static IconData walletIcon(String type) => switch (type) {
        'cash' => Icons.payments_rounded,
        'bank' => Icons.account_balance_rounded,
        'e-wallet' => Icons.phone_android_rounded,
        _ => Icons.credit_card_rounded,
      };

  static const List<({List<String> words, IconData icon, String swatch})> _budgets = [
    (words: ['makan', 'jajan', 'sarapan', 'lauk', 'snack'], icon: Icons.restaurant_rounded, swatch: 'orange'),
    (words: ['kopi', 'ngopi'], icon: Icons.coffee_rounded, swatch: 'brown'),
    (words: ['bensin', 'bbm', 'pertalite', 'pertamax'], icon: Icons.local_gas_station_rounded, swatch: 'coral'),
    (words: ['transport', 'ojek', 'gojek', 'grab', 'parkir', 'tol'], icon: Icons.directions_car_rounded, swatch: 'cobalt'),
    (words: ['servis', 'service', 'bengkel', 'motor', 'mobil'], icon: Icons.build_rounded, swatch: 'slate'),
    (words: ['kos', 'kost', 'sewa', 'kontrakan', 'rumah', 'cicilan'], icon: Icons.home_rounded, swatch: 'indigo'),
    (words: ['listrik', 'token', 'pln'], icon: Icons.bolt_rounded, swatch: 'gold'),
    (words: ['air', 'galon', 'pdam'], icon: Icons.water_drop_rounded, swatch: 'sky'),
    (words: ['laundry', 'cuci'], icon: Icons.local_laundry_service_rounded, swatch: 'cyan'),
    (words: ['cukur', 'potong rambut', 'salon', 'skincare'], icon: Icons.content_cut_rounded, swatch: 'magenta'),
    (words: ['internet', 'wifi', 'kuota internet', 'pulsa', 'paket data'], icon: Icons.wifi_rounded, swatch: 'violet'),
    (words: ['langganan', 'netflix', 'spotify', 'youtube'], icon: Icons.subscriptions_rounded, swatch: 'rose'),
    (words: ['belanja', 'bulanan', 'pasar', 'sabun'], icon: Icons.shopping_basket_rounded, swatch: 'plum'),
    (words: ['sedekah', 'zakat', 'donasi', 'infaq', 'infak'], icon: Icons.volunteer_activism_rounded, swatch: 'emerald'),
    (words: ['gym', 'olahraga', 'futsal'], icon: Icons.fitness_center_rounded, swatch: 'lime'),
    (words: ['obat', 'dokter', 'bpjs', 'sehat'], icon: Icons.medical_services_rounded, swatch: 'rose'),
    (words: ['kuliah', 'sekolah', 'spp', 'ukt', 'buku', 'kursus'], icon: Icons.school_rounded, swatch: 'teal'),
    (words: ['tabung', 'nabung', 'invest'], icon: Icons.savings_rounded, swatch: 'sage'),
  ];

  static ({IconData icon, String? swatch}) budget(String name) {
    final lower = name.toLowerCase();
    for (final e in _budgets) {
      for (final w in e.words) {
        // Kata pendek harus utuh: "kos" bukan "kosmetik".
        final end = w.length <= 3 ? '\\b' : '';
        if (RegExp('\\b${RegExp.escape(w)}$end').hasMatch(lower)) {
          return (icon: e.icon, swatch: e.swatch);
        }
      }
    }
    return (icon: Icons.pie_chart_rounded, swatch: null);
  }
}
