import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tally/core/theme/app_section.dart';

class AppTheme {
  AppTheme._();

  static const fontFamily = 'PlusJakartaSans';

  // Netral (terang), sedikit kebiruan supaya menyatu dengan warna aksen
  static const Color black = Color(0xFF12141F);
  static const Color white = Color(0xFFFFFFFF);
  static const Color lightBg = Color(0xFFF4F6FC);
  static const Color grey100 = Color(0xFFECEFF8);
  static const Color grey200 = Color(0xFFE1E5F1);
  static const Color grey400 = Color(0xFF8A90A8);
  static const Color grey600 = Color(0xFF585E76);

  // Netral (gelap)
  static const Color darkBg = Color(0xFF0B0D16);
  static const Color darkCard = Color(0xFF161A28);
  static const Color darkBorder = Color(0xFF252B3D);
  static const Color darkSubtle = Color(0xFF1F2436);
  static const Color darkText = Color(0xFFF2F4FC);
  static const Color darkTextMuted = Color(0xFF767E9C);
  static const Color darkTextSecondary = Color(0xFFA6ADC6);

  static SystemUiOverlayStyle _overlay(Color bar, Brightness icons) => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        statusBarBrightness: icons == Brightness.dark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: bar,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      );

  static final SystemUiOverlayStyle systemUiStyle = _overlay(white, Brightness.dark);
  static final SystemUiOverlayStyle darkSystemUiStyle = _overlay(darkCard, Brightness.light);

  static bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

  static Color _pick(BuildContext context, Color light, Color dark) => isDark(context) ? dark : light;

  // --- Permukaan & teks ---
  static Color bg(BuildContext context) => _pick(context, lightBg, darkBg);
  static Color cardBg(BuildContext context) => _pick(context, white, darkCard);
  static Color border(BuildContext context) => _pick(context, grey200, darkBorder);
  static Color subtleBg(BuildContext context) => _pick(context, grey100, darkSubtle);
  static Color textPrimary(BuildContext context) => _pick(context, black, darkText);
  static Color textSecondary(BuildContext context) => _pick(context, grey600, darkTextSecondary);

  /// Hanya untuk petunjuk & hiasan, bukan informasi penting.
  static Color textMuted(BuildContext context) => _pick(context, grey400, darkTextMuted);

  // --- Warna makna ---
  static Color income(BuildContext context) =>
      _pick(context, const Color(0xFF0B8A52), const Color(0xFF3DDC97));
  static Color expense(BuildContext context) =>
      _pick(context, const Color(0xFFD62F3C), const Color(0xFFFF7F7F));
  static Color transfer(BuildContext context) =>
      _pick(context, const Color(0xFF1F66DB), const Color(0xFF74A9FF));
  static Color warning(BuildContext context) =>
      _pick(context, const Color(0xFFA85B00), const Color(0xFFFFBC5E));
  static Color error(BuildContext context) => expense(context);

  // --- Aksen bagian aktif (lihat [SectionTheme]) ---
  static Color accent(BuildContext context) => Theme.of(context).colorScheme.primary;
  static Color onAccent(BuildContext context) => Theme.of(context).colorScheme.onPrimary;

  /// Latar tipis dari [color], untuk ubin ikon, label, dan pilihan aktif.
  static Color tint(BuildContext context, Color color) =>
      color.withValues(alpha: isDark(context) ? 0.18 : 0.11);

  // Nama lama, dipakai layar yang sudah ada
  static Color primaryButtonBg(BuildContext context) => accent(context);
  static Color primaryButtonText(BuildContext context) => onAccent(context);
  static Color chipBg(BuildContext context) => subtleBg(context);
  static Color inputBg(BuildContext context) => subtleBg(context);
  static Color borderStrong(BuildContext context) => border(context);
  static const Color grey800 = Color(0xFF333333);
  static const Color darkBorderStrong = darkBorder;

  static SystemUiOverlayStyle currentSystemUiStyle(BuildContext context) =>
      isDark(context) ? darkSystemUiStyle : systemUiStyle;

  /// Angka uang: lebar digit sama supaya kolom nominal rapi.
  static TextStyle amount(double size, Color color, {FontWeight weight = FontWeight.w700}) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: size >= 24 ? -0.8 : -0.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static final ThemeData lightTheme = forSection(AppSection.home, Brightness.light);
  static final ThemeData darkTheme = forSection(AppSection.home, Brightness.dark);

  static final _cache = <(Color, Brightness), ThemeData>{};

  static ThemeData forSection(AppSection section, Brightness brightness) =>
      forAccent(section.accent(brightness), brightness);

  static ThemeData forAccent(Color accent, Brightness brightness) =>
      _cache.putIfAbsent((accent, brightness), () => _build(accent, brightness));

  static ThemeData _build(Color accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final bg = dark ? darkBg : lightBg;
    final card = dark ? darkCard : white;
    final subtle = dark ? darkSubtle : grey100;
    final line = dark ? darkBorder : grey200;
    final text = dark ? darkText : black;
    final textSoft = dark ? darkTextSecondary : grey600;
    final muted = dark ? darkTextMuted : grey400;
    // Aksen tema gelap terang, jadi teks di atasnya gelap.
    final onAccent = dark ? const Color(0xFF0B0D16) : white;

    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness).copyWith(
      primary: accent,
      onPrimary: onAccent,
      secondary: accent,
      onSecondary: onAccent,
      primaryContainer: accent.withValues(alpha: dark ? 0.22 : 0.14),
      onPrimaryContainer: text,
      secondaryContainer: accent.withValues(alpha: dark ? 0.22 : 0.14),
      onSecondaryContainer: text,
      error: dark ? const Color(0xFFFF7F7F) : const Color(0xFFD62F3C),
      onError: onAccent,
      surface: card,
      onSurface: text,
      onSurfaceVariant: textSoft,
      surfaceContainerHighest: subtle,
      outline: line,
      outlineVariant: line,
      surfaceTint: Colors.transparent,
    );

    OutlineInputBorder border(Color color, [double width = 1.5]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
        );

    const buttonText = TextStyle(fontFamily: fontFamily, fontSize: 15, fontWeight: FontWeight.w700);
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      splashFactory: InkSparkle.splashFactory,
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: dark ? darkSystemUiStyle : systemUiStyle,
        iconTheme: IconThemeData(color: text),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: text,
          letterSpacing: -0.4,
        ),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: text,
        ),
        contentTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, height: 1.45, color: textSoft),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w600, color: text),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? darkSubtle : black,
        contentTextStyle: const TextStyle(fontFamily: fontFamily, fontSize: 13, color: white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: onAccent,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        extendedTextStyle: buttonText,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onAccent : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : subtle,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtle,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: border(line, 0),
        enabledBorder: border(line, 0),
        focusedBorder: border(accent),
        errorBorder: border(scheme.error),
        focusedErrorBorder: border(scheme.error),
        hintStyle: TextStyle(color: muted, fontWeight: FontWeight.w500),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
          disabledBackgroundColor: subtle,
          disabledForegroundColor: muted,
          elevation: 0,
          textStyle: buttonText,
          shape: buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: line, width: 1.5),
          textStyle: buttonText,
          shape: buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent, textStyle: buttonText),
      ),
    );
  }
}

/// Memasang aksen suatu bagian untuk seluruh isi [child]. Lembar dan dialog yang
/// dibuka dari dalamnya ikut memakai aksen yang sama.
class SectionTheme extends StatelessWidget {
  final AppSection section;
  final Widget child;

  const SectionTheme({super.key, required this.section, required this.child});

  @override
  Widget build(BuildContext context) => Theme(
        data: AppTheme.forSection(section, Theme.of(context).brightness),
        child: child,
      );
}
