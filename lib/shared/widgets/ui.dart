import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';

/// Komponen tampilan bersama Tally v2. Layar memakai ini supaya radius, jarak,
/// warna, dan animasi seragam.

const kScreenPadding = EdgeInsets.symmetric(horizontal: 20);

List<BoxShadow> softShadow(BuildContext context) => AppTheme.isDark(context)
    ? const []
    : const [BoxShadow(color: Color(0x0F2A3560), blurRadius: 20, offset: Offset(0, 6))];

/// Kartu dasar. Tidak bergaris; terangkat dari latar lewat warna & bayangan.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.radius = 22,
  });

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: softShadow(context)),
      child: Material(
        color: color ?? AppTheme.cardBg(context),
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Kartu utama tiap layar: gradien warna bagian dengan motif turus Tally.
/// Teks di dalamnya memakai [onHero] dan [onHeroSoft].
class HeroCard extends StatelessWidget {
  final AppSection section;
  final Widget child;
  final EdgeInsetsGeometry padding;

  static const onHero = Colors.white;
  static const onHeroSoft = Color(0xDEFFFFFF);

  const HeroCard({
    super.key,
    required this.section,
    required this.child,
    this.padding = const EdgeInsets.all(22),
  });

  @override
  Widget build(BuildContext context) {
    final colors = section.gradient;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: AppTheme.isDark(context) ? 0.22 : 0.32),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: CustomPaint(
        painter: const TallyMarksPainter(),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Panel tembus di dalam [HeroCard], untuk angka pendamping.
class HeroPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const HeroPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: const Color(0x26FFFFFF),
          borderRadius: BorderRadius.circular(18),
        ),
        child: child,
      );
}

/// Empat turus dan satu garis miring, bentuk yang sama dengan logo Tally.
class TallyMarksPainter extends CustomPainter {
  final Color color;

  const TallyMarksPainter({this.color = const Color(0x14FFFFFF)});

  @override
  void paint(Canvas canvas, Size size) {
    final h = math.min(size.height * 1.05, 230.0);
    final stroke = h * 0.15;
    final gap = h * 0.215;
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    final left = size.width - gap * 3.4;
    final top = size.height * 0.5 - h * 0.36;
    // Satu path supaya warna tembus tidak menumpuk di persilangan.
    canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, color.a));
    paint.color = color.withValues(alpha: 1);
    for (var i = 0; i < 4; i++) {
      final x = left + gap * i;
      final inset = (i == 0 || i == 3) ? h * 0.04 : 0.0;
      canvas.drawLine(Offset(x, top + inset), Offset(x, top + h * 0.72 - inset), paint);
    }
    canvas.drawLine(
      Offset(left - gap * 0.55, top + h * 0.55),
      Offset(left + gap * 3.55, top + h * 0.17),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(TallyMarksPainter old) => old.color != color;
}

/// Ubin ikon berwarna tipis.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool filled;

  const IconTile({
    super.key,
    required this.icon,
    required this.color,
    this.size = 46,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? color : AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(size * 0.34),
        ),
        child: Icon(
          icon,
          size: size * 0.48,
          color: filled ? (AppTheme.isDark(context) ? AppTheme.darkBg : Colors.white) : color,
        ),
      );
}

/// Label kecil berwarna, misalnya nama kuota atau status.
class TagChip extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;

  const TagChip(this.label, {super.key, this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, c),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pilihan filter berbentuk pil.
class PillChoice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  const PillChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.accent(context);
    final fg = selected
        ? (AppTheme.isDark(context) ? AppTheme.darkBg : Colors.white)
        : AppTheme.textPrimary(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        // Bernuansa, bukan warna kartu: pil juga dipakai di atas kartu dan lembar.
        color: selected ? c : AppTheme.tint(context, c),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: selected ? fg : c),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef SegmentItem<T> = ({T value, String label, IconData? icon, Color? color});

/// Pengalih beberapa pilihan setara dengan latar yang bergeser ke pilihan aktif.
class SegmentedTabs<T> extends StatelessWidget {
  final List<SegmentItem<T>> items;
  final T value;
  final ValueChanged<T> onChanged;

  const SegmentedTabs({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final index = math.max(0, items.indexWhere((e) => e.value == value));
    final accent = items[index].color ?? AppTheme.accent(context);
    final onAccent = AppTheme.isDark(context) ? AppTheme.darkBg : Colors.white;
    final x = items.length == 1 ? 0.0 : -1 + 2 * index / (items.length - 1);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.subtleBg(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment(x, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / items.length,
                heightFactor: 1,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(items[i].value),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (items[i].icon != null) ...[
                              Icon(
                                items[i].icon,
                                size: 17,
                                color: i == index ? onAccent : AppTheme.textSecondary(context),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  items[i].label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: i == index ? onAccent : AppTheme.textSecondary(context),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Batang kemajuan yang bergerak ke nilainya. [value] boleh lebih dari 1.
class ProgressBar extends StatelessWidget {
  final double value;
  final Color color;
  final Color? track;
  final double height;

  const ProgressBar({
    super.key,
    required this.value,
    required this.color,
    this.track,
    this.height = 9,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.isFinite ? value.clamp(0.0, 1.0) : 0.0),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: Container(
            height: height,
            color: track ?? AppTheme.subtleBg(context),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height)),
              ),
            ),
          ),
        ),
      );
}

/// Nominal besar yang mengecil otomatis supaya tidak pernah terpotong, dan
/// berhitung ke nilai baru saat berubah.
class BigAmount extends StatelessWidget {
  final int value;
  final double size;
  final Color color;

  const BigAmount(this.value, {super.key, this.size = 34, required this.color});

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.toDouble()),
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Text(
            CurrencyFormatter.format(v.round()),
            maxLines: 1,
            style: AppTheme.amount(size, color, weight: FontWeight.w800),
          ),
        ),
      );
}

/// Judul bagian dengan keterangan atau tombol di kanan.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? badge;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.badge, this.trailing});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                ),
                if (badge != null) ...[const SizedBox(width: 8), badge!],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
}

/// Keadaan kosong: ajakan untuk mulai, bukan sekadar pemberitahuan.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accent(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon: icon, color: accent, size: 72),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.45, color: AppTheme.textSecondary(context)),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Membuka lembar bawah di atas bilah tab, supaya tab tidak bisa diganti selama form terbuka.
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder}) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: builder,
    );

/// Kerangka lembar bawah: pegangan, judul, isi yang bisa digulir di atas
/// keyboard, dan tombol utama yang selalu terlihat.
class SheetFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? color;
  final Widget child;
  final Widget? footer;

  /// Alasan gagal menyimpan. Tampil di atas tombol, karena SnackBar tertutup oleh lembar ini.
  final String? error;

  const SheetFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.color,
    required this.child,
    this.footer,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safeBottom = math.max(media.viewPadding.bottom, 12.0);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
        child: Material(
          color: AppTheme.cardBg(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppTheme.border(context),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      IconTile(icon: icon!, color: color ?? AppTheme.accent(context), size: 42),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, footer == null ? safeBottom + 8 : 16),
                  child: child,
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppTheme.tint(context, AppTheme.error(context)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline_rounded, size: 18, color: AppTheme.error(context)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            error!,
                            style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textPrimary(context)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (footer != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    8,
                    20,
                    media.viewInsets.bottom > 0 ? 12 : safeBottom + 4,
                  ),
                  child: footer,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Label di atas kolom isian.
class FieldLabel extends StatelessWidget {
  final String text;
  final String? hint;

  const FieldLabel(this.text, {super.key, this.hint});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary(context),
              ),
            ),
            if (hint != null)
              Text(hint!, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context))),
          ],
        ),
      );
}

/// Tombol utama selebar lembar, dengan keadaan menyimpan.
class SubmitButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  const SubmitButton({super.key, required this.label, this.loading = false, this.onPressed});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: loading ? null : onPressed,
          child: loading
              ? SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: AppTheme.accent(context)),
                )
              : Text(label),
        ),
      );
}

/// Dialog konfirmasi. [message] menyebut akibatnya. True jika dilanjutkan.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final color = destructive ? AppTheme.error(ctx) : AppTheme.accent(ctx);
      return AlertDialog(
        // Pesan panjang di teks besar harus tetap terbaca utuh.
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: AppTheme.textSecondary(ctx)),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}
