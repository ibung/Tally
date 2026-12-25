import 'package:flutter/material.dart';

/// Bagian aplikasi. Tiap bagian punya warna aksen sendiri supaya pengguna tahu
/// sedang berada di mana hanya dari warnanya.
enum AppSection {
  home(
    light: Color(0xFF3557F0),
    dark: Color(0xFF7C95FF),
    gradient: [Color(0xFF1F2FB0), Color(0xFF3D63F2)],
  ),
  history(
    light: Color(0xFF7A3FE0),
    dark: Color(0xFFB08BFF),
    gradient: [Color(0xFF451C9E), Color(0xFF7A45E5)],
  ),
  wallets(
    light: Color(0xFF087F7A),
    dark: Color(0xFF2CD4C4),
    gradient: [Color(0xFF065452), Color(0xFF0A7F79)],
  ),
  budgets(
    light: Color(0xFFC94C08),
    dark: Color(0xFFFF9A4D),
    gradient: [Color(0xFF9A2B0B), Color(0xFFCB4D0B)],
  ),
  categories(
    light: Color(0xFFC92F78),
    dark: Color(0xFFFF7DB4),
    gradient: [Color(0xFF8C1C56), Color(0xFFC9337B)],
  );

  const AppSection({required this.light, required this.dark, required this.gradient});

  final Color light;
  final Color dark;

  /// Gradien kartu utama. Cukup gelap untuk teks putih pada kedua tema.
  final List<Color> gradient;

  Color accent(Brightness brightness) => brightness == Brightness.dark ? dark : light;
}
