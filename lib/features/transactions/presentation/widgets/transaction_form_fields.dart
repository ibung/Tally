import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/core/utils/rupiah_input_formatter.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Kolom nominal: angka paling besar di form, mengecil sendiri supaya nominal panjang tetap utuh.
class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const AmountField({super.key, required this.controller, required this.onChanged});

  static const _size = 38.0;
  static const _padding = 18.0;

  /// Ukuran huruf terbesar yang memuat [text] selebar [width].
  double _fit(BuildContext context, String text, double width, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = painter.width + 4; // ruang kursor
    painter.dispose();
    return needed <= width ? _size : _size * width / needed;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accent(context);
    final base = DefaultTextStyle.of(context).style.merge(
          AppTheme.amount(_size, accent, weight: FontWeight.w800),
        );
    OutlineInputBorder border([BorderSide side = BorderSide.none]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: side);

    return Semantics(
      label: 'Nominal transaksi',
      child: LayoutBuilder(
        builder: (context, box) {
          final size = _fit(context, controller.text, box.maxWidth - 2 * _padding, base);
          final style = base.copyWith(fontSize: size);
          return TextFormField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: const [RupiahInputFormatter()],
            onChanged: onChanged,
            textAlign: TextAlign.center,
            style: style,
            // Tinggi kolom tetap walau hurufnya mengecil.
            strutStyle: const StrutStyle(fontSize: _size, forceStrutHeight: true),
            decoration: InputDecoration(
              hintText: 'Rp 0',
              hintStyle: style.copyWith(color: accent.withValues(alpha: 0.55)),
              fillColor: AppTheme.tint(context, accent),
              contentPadding: const EdgeInsets.symmetric(horizontal: _padding, vertical: 20),
              enabledBorder: border(),
              focusedBorder: border(BorderSide(color: accent, width: 1.5)),
            ),
          );
        },
      ),
    );
  }
}

/// Satu pilihan pada [ChoiceField], dengan ikon dan warnanya sendiri.
typedef Choice = ({String id, String label, String? detail, IconData icon, Color color});

/// Pilihan kategori, dompet, atau kuota. [value] harus salah satu dari [choices], atau null.
class ChoiceField extends StatelessWidget {
  final String label;
  final String hint;
  final IconData hintIcon;
  final String? value;
  final List<Choice> choices;
  final ValueChanged<String> onChanged;
  final Widget? action;

  const ChoiceField({
    super.key,
    required this.label,
    required this.hint,
    required this.hintIcon,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (action == null)
            FieldLabel(label)
          else
            // Di teks besar tombolnya turun ke baris sendiri.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [FieldLabel(label), action!],
            ),
          DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            isDense: false,
            itemHeight: null,
            menuMaxHeight: MediaQuery.sizeOf(context).height * 0.6,
            borderRadius: BorderRadius.circular(18),
            // Di tema gelap warna menu harus beda dari lembar di belakangnya.
            dropdownColor: AppTheme.isDark(context) ? AppTheme.subtleBg(context) : AppTheme.cardBg(context),
            icon: Icon(Icons.expand_more_rounded, color: AppTheme.textSecondary(context)),
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.fromLTRB(12, 5, 0, 5),
            ),
            hint: _ChoiceRow(
              icon: hintIcon,
              color: AppTheme.textSecondary(context),
              label: hint,
              labelColor: AppTheme.textSecondary(context),
            ),
            selectedItemBuilder: (context) => [
              for (final c in choices)
                _ChoiceRow(icon: c.icon, color: c.color, label: c.label, detail: c.detail),
            ],
            items: [
              for (final c in choices)
                DropdownMenuItem(
                  value: c.id,
                  child: _ChoiceRow(
                    icon: c.icon,
                    color: c.color,
                    label: c.label,
                    detail: c.detail,
                    maxLines: 2,
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) onChanged(id);
            },
          ),
        ],
      );
}

class _ChoiceRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final Color? labelColor;
  final String? detail;
  final int maxLines;

  const _ChoiceRow({
    required this.icon,
    required this.color,
    required this.label,
    this.labelColor,
    this.detail,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            IconTile(icon: icon, color: color, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: labelColor ?? AppTheme.textPrimary(context),
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      maxLines: maxLines,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Tanggal dan jam sebagai dua tombol terpisah: mengganti tanggal tidak harus melewati jam.
class DateTimeFields extends StatelessWidget {
  final DateTime value;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  const DateTimeFields({
    super.key,
    required this.value,
    required this.onPickDate,
    required this.onPickTime,
  });

  @override
  Widget build(BuildContext context) {
    final date = DateFormatter.formatDate(value);
    final relative = DateFormatter.formatRelative(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Tanggal & Waktu Transaksi'),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _TapField(
                icon: Icons.calendar_today_rounded,
                value: date,
                detail: relative == date ? DateFormatter.formatFullDay(value).split(',').first : relative,
                onTap: onPickDate,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _TapField(
                icon: Icons.schedule_rounded,
                value: DateFormatter.formatTime(value),
                detail: 'Jam',
                onTap: onPickTime,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TapField extends StatelessWidget {
  final IconData icon;
  final String value;
  final String detail;
  final VoidCallback onTap;

  const _TapField({
    required this.icon,
    required this.value,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: AppTheme.subtleBg(context),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: AppTheme.accent(context)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            value,
                            maxLines: 1,
                            style: AppTheme.amount(14.5, AppTheme.textPrimary(context)),
                          ),
                        ),
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Keterangan berwarna di dalam form: saldo kurang, kuota terlewati, belum ada kategori.
class FormNotice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final Widget? action;

  const FormNotice({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textPrimary(context)),
              ),
            ),
            if (action != null) ...[const SizedBox(width: 10), action!],
          ],
        ),
      );
}
