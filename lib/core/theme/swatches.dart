import 'package:flutter/material.dart';

/// Satu warna identitas (kategori, dompet, kuota) dengan varian terang & gelap.
/// Yang disimpan ke database adalah hex varian terang.
class Swatch {
  final String key;
  final Color light;
  final Color dark;

  const Swatch(this.key, this.light, this.dark);

  Color of(Brightness brightness) => brightness == Brightness.dark ? dark : light;

  String get hex => '#${(light.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

class Swatches {
  Swatches._();

  static const all = <Swatch>[
    Swatch('orange', Color(0xFFDB5A07), Color(0xFFFF9A4D)),
    Swatch('cobalt', Color(0xFF3557F0), Color(0xFF7C95FF)),
    Swatch('emerald', Color(0xFF0B8A52), Color(0xFF3DDC97)),
    Swatch('magenta', Color(0xFFBE2C9C), Color(0xFFF57FDD)),
    Swatch('amber', Color(0xFFB07300), Color(0xFFFFC94D)),
    Swatch('violet', Color(0xFF7A3FE0), Color(0xFFB08BFF)),
    Swatch('cyan', Color(0xFF07849A), Color(0xFF3ED6EE)),
    Swatch('rose', Color(0xFFD42B5B), Color(0xFFFF7397)),
    Swatch('lime', Color(0xFF5B8A0B), Color(0xFFB2E34C)),
    Swatch('indigo', Color(0xFF5546D8), Color(0xFF9A8CFF)),
    Swatch('teal', Color(0xFF087F7A), Color(0xFF2CD4C4)),
    Swatch('coral', Color(0xFFD9432F), Color(0xFFFF8474)),
    Swatch('sky', Color(0xFF0A7CBB), Color(0xFF52C1F7)),
    Swatch('brown', Color(0xFF96592B), Color(0xFFE0A676)),
    Swatch('plum', Color(0xFF8E2F7A), Color(0xFFE28AD0)),
    Swatch('gold', Color(0xFF85750F), Color(0xFFE0CE55)),
    Swatch('sage', Color(0xFF3B7766), Color(0xFF84CDB8)),
    Swatch('slate', Color(0xFF5B6685), Color(0xFFA0ABC9)),
  ];

  static final _byKey = {for (final s in all) s.key: s};

  static Swatch byKey(String key) => _byKey[key] ?? neutral;

  /// Dipakai untuk data tanpa identitas, misalnya transaksi tanpa kategori.
  static final Swatch neutral = all.last;

  /// Warna yang dipilih pengguna. Null jika kosong atau masih warna bawaan versi
  /// lama ('#0A0A0A'), sehingga aplikasi boleh memilihkan warnanya.
  static Swatch? fromHex(String? hex) {
    final cleaned = hex?.replaceFirst('#', '').toUpperCase();
    if (cleaned == null || cleaned.length != 6 || cleaned == '0A0A0A') return null;
    for (final s in all) {
      if (s.hex.substring(1) == cleaned) return s;
    }
    return null;
  }

  /// Membagikan warna ke [items] sesuai urutan. Pilihan pengguna selalu dipakai;
  /// sisanya mendapat warna [preferred], atau warna lain yang belum terpakai
  /// kalau sudah diambil, supaya dua item tidak tampil kembar.
  static Map<String, Swatch> assign(
    Iterable<({String id, String? hex, String? preferred})> items,
  ) {
    final result = <String, Swatch>{};
    final used = <String>{};

    for (final item in items) {
      final chosen = fromHex(item.hex);
      if (chosen != null) {
        result[item.id] = chosen;
        used.add(chosen.key);
      }
    }

    // Slate dicadangkan untuk "tanpa kategori".
    final pool = all.where((s) => s.key != neutral.key).toList();
    var overflow = 0;
    for (final item in items) {
      if (result.containsKey(item.id)) continue;
      final preferred = item.preferred == null ? null : _byKey[item.preferred];
      Swatch? pick = preferred != null && !used.contains(preferred.key) ? preferred : null;
      pick ??= pool.where((s) => !used.contains(s.key)).firstOrNull;
      pick ??= pool[overflow++ % pool.length];
      result[item.id] = pick;
      used.add(pick.key);
    }
    return result;
  }
}
