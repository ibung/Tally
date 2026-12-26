import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';

const _radius = Radius.circular(22);

/// Potongan mendatar dari satu kartu hari, tampilannya sama dengan `AppCard`. Kartunya dipotong
/// per baris supaya hari dengan ratusan transaksi tidak dibangun sekaligus.
class DayCardSlice extends StatelessWidget {
  final bool isFirst;
  final bool isLast;
  final Widget child;

  const DayCardSlice({
    super.key,
    required this.isFirst,
    required this.isLast,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _SlicePainter(
          isFirst: isFirst,
          isLast: isLast,
          color: AppTheme.cardBg(context),
          shadow: AppTheme.isDark(context)
              ? null
              : BoxShadow(
                  color: AppTheme.black.withValues(alpha: 0.06),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: isFirst ? _radius : Radius.zero,
            bottom: isLast ? _radius : Radius.zero,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: EdgeInsets.only(top: isFirst ? 6 : 0, bottom: isLast ? 6 : 0),
              child: child,
            ),
          ),
        ),
      );
}

class _SlicePainter extends CustomPainter {
  final bool isFirst;
  final bool isLast;
  final Color color;
  final BoxShadow? shadow;

  const _SlicePainter({
    required this.isFirst,
    required this.isLast,
    required this.color,
    required this.shadow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Di sisi yang bersambung kartu digambar melewati tepi lalu dipotong, jadi sudut bulat dan
    // bayangannya hanya muncul di ujung kartu.
    const beyond = 60.0;
    final card = RRect.fromLTRBR(
      0,
      isFirst ? 0 : -beyond,
      size.width,
      isLast ? size.height : size.height + beyond,
      _radius,
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(
      -beyond,
      isFirst ? -beyond : 0,
      size.width + beyond,
      // Lebih 1 supaya tidak ada garis tipis di antara dua potongan.
      isLast ? size.height + beyond : size.height + 1,
    ));
    if (shadow case final shadow?) {
      canvas.drawRRect(card.shift(shadow.offset), shadow.toPaint());
    }
    canvas.drawRRect(card, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SlicePainter old) =>
      old.isFirst != isFirst ||
      old.isLast != isLast ||
      old.color != color ||
      old.shadow != shadow;
}
