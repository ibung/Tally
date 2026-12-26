import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/shared/widgets/ui.dart';

/// PDF yang sudah jadi, untuk dilihat lalu dicetak atau dibagikan.
class ReportPreviewScreen extends StatefulWidget {
  final Uint8List bytes;
  final String fileName;

  const ReportPreviewScreen({super.key, required this.bytes, required this.fileName});

  @override
  State<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends State<ReportPreviewScreen> {
  bool _busy = false;

  /// Metode, bukan closure: PdfPreview menggambar ulang semua halaman kalau fungsinya berganti.
  Future<Uint8List> _document(PdfPageFormat _) async => widget.bytes;

  Future<void> _run(Future<Object?> Function() action, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      debugPrint('$failure $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _print() => _run(
        () => Printing.layoutPdf(
          onLayout: _document,
          name: widget.fileName,
          format: PdfPageFormat.a4,
        ),
        'Laporan gagal dicetak. Coba lagi.',
      );

  void _share() => _run(
        () => Printing.sharePdf(bytes: widget.bytes, filename: widget.fileName),
        'Laporan gagal dibagikan. Coba lagi.',
      );

  @override
  Widget build(BuildContext context) => SectionTheme(
        section: AppSection.home,
        child: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Pratinjau laporan')),
            body: PdfPreview(
              build: _document,
              useActions: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              loadingWidget: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      'Menyiapkan pratinjau...',
                      style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context)),
                    ),
                  ],
                ),
              ),
              onError: (_, __) => const Center(
                child: SingleChildScrollView(
                  child: EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Pratinjau tidak bisa ditampilkan',
                    message: 'PDF-nya sudah jadi. Kamu tetap bisa membagikan atau mencetaknya.',
                  ),
                ),
              ),
              scrollViewDecoration: BoxDecoration(color: AppTheme.bg(context)),
            ),
            bottomNavigationBar: Material(
              color: AppTheme.cardBg(context),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _print,
                          icon: const Icon(Icons.print_rounded, size: 20),
                          label: const _ButtonLabel('Cetak'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _busy ? null : _share,
                          icon: const Icon(Icons.share_rounded, size: 20),
                          label: const _ButtonLabel('Bagikan'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ButtonLabel extends StatelessWidget {
  final String text;

  const _ButtonLabel(this.text);

  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, child: Text(text));
}
