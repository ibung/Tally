import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/services/report_pdf_service.dart';
import 'package:tally/core/theme/app_section.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/reports/presentation/providers/report_providers.dart';
import 'package:tally/features/reports/presentation/report_preview_screen.dart';
import 'package:tally/features/reports/presentation/widgets/report_category_list.dart';
import 'package:tally/features/reports/presentation/widgets/report_summary.dart';
import 'package:tally/features/reports/presentation/widgets/report_trend_card.dart';
import 'package:tally/shared/models/report_model.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

enum _PeriodPreset {
  thisMonth('Bulan ini'),
  lastMonth('Bulan lalu'),
  last3Months('3 bulan'),
  thisYear('Tahun ini'),
  custom('Pilih tanggal');

  final String label;
  const _PeriodPreset(this.label);
}

/// Ringkasan keuangan satu periode, yang juga bisa dijadikan PDF.
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const SectionTheme(section: AppSection.home, child: _ReportsView());
}

class _ReportsView extends ConsumerStatefulWidget {
  const _ReportsView();

  @override
  ConsumerState<_ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends ConsumerState<_ReportsView> {
  _PeriodPreset _preset = _PeriodPreset.thisMonth;
  bool _includeDetails = true;
  bool _building = false;

  Future<void> _selectPreset(_PeriodPreset preset) async {
    final today = ref.read(todayProvider);
    final ReportPeriod? period = switch (preset) {
      _PeriodPreset.thisMonth => ReportPeriod.thisMonth(today),
      _PeriodPreset.lastMonth => ReportPeriod.lastMonth(today),
      _PeriodPreset.last3Months => ReportPeriod.last3Months(today),
      _PeriodPreset.thisYear => ReportPeriod.thisYear(today),
      _PeriodPreset.custom => await _pickCustomPeriod(),
    };
    if (period == null || !mounted) return;
    setState(() => _preset = preset);
    ref.read(reportPeriodProvider.notifier).state = period;
  }

  Future<ReportPeriod?> _pickCustomPeriod() async {
    final current = ref.read(reportPeriodProvider);
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: current.start, end: current.end),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null) return null;
    return ReportPeriod(start: picked.start, end: picked.end);
  }

  Future<void> _buildPdf(ReportData data) async {
    if (_building) return;
    HapticFeedback.lightImpact();
    setState(() => _building = true);

    Uint8List? bytes;
    try {
      bytes = await ref.read(reportPdfBuilderProvider)(
        data,
        includeDetails: _includeDetails,
        categorySwatches: ref.read(categorySwatchesProvider),
      );
    } catch (e) {
      debugPrint('PDF gagal dibuat: $e');
    }
    if (!mounted) return;
    setState(() => _building = false);

    if (bytes == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PDF gagal dibuat. Coba lagi.')));
      return;
    }
    // Pengguna sudah membuka hal lain selama PDF disusun: jangan menimpanya.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final document = bytes;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportPreviewScreen(
          bytes: document,
          fileName: ReportPdfService.fileName(data.period),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Lewat tengah malam "Bulan ini" dan sejenisnya bergeser. Tanggal pilihan sendiri tidak.
    ref.listen(todayProvider, (_, __) {
      if (_preset != _PeriodPreset.custom) _selectPreset(_preset);
    });
    final report = ref.watch(reportDataProvider);
    // Setelah gagal memuat, angka lama masih tersimpan tapi tidak tampil, jadi jangan dicetak.
    final printable = report.hasError ? null : report.valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Laporan')),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: kScreenPadding,
            child: Row(
              children: [
                for (final (i, preset) in _PeriodPreset.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  PillChoice(
                    label: preset.label,
                    icon: preset == _PeriodPreset.custom ? Icons.date_range_rounded : null,
                    selected: preset == _preset,
                    onTap: () => _selectPreset(preset),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: kScreenPadding,
            child: report.when(
              skipLoadingOnReload: true,
              loading: () => const AppCard(
                child: SizedBox(height: 260, child: Center(child: CircularProgressIndicator())),
              ),
              error: (_, __) => _Message(
                child: EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: 'Laporan gagal dimuat',
                  message: 'Datamu masih tersimpan di HP ini. Coba muat ulang.',
                  actionLabel: 'Muat ulang',
                  onAction: () => ref.invalidate(reportDataProvider),
                ),
              ),
              data: (data) => data.isEmpty
                  ? _Message(
                      child: EmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: 'Laporan masih kosong',
                        message: 'Belum ada pemasukan atau pengeluaran pada ${data.period.label}. '
                            'Coba pilih periode lain di atas.',
                      ),
                    )
                  : _ReportBody(data: data),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _PdfBar(
        includeDetails: _includeDetails,
        onIncludeDetails: _building ? null : (v) => setState(() => _includeDetails = v),
        building: _building,
        onBuild: printable == null || printable.isEmpty ? null : () => _buildPdf(printable),
      ),
    );
  }
}

class _ReportBody extends StatelessWidget {
  final ReportData data;

  const _ReportBody({required this.data});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportHero(data: data),
          const SizedBox(height: 12),
          ReportCashFlowCard(data: data),
          if (data.totalExpense > 0 && data.trend.length > 1) ...[
            const SizedBox(height: 24),
            ReportTrendCard(data: data),
          ],
          if (data.expenseCategories.isNotEmpty) ...[
            const SizedBox(height: 24),
            ReportCategoryList(title: 'Pengeluaran per Kategori', lines: data.expenseCategories),
          ],
          if (data.incomeCategories.isNotEmpty) ...[
            const SizedBox(height: 24),
            ReportCategoryList(title: 'Pemasukan per Kategori', lines: data.incomeCategories),
          ],
        ],
      );
}

/// Pilihan isi PDF dan tombol pembuatnya, selalu terlihat di bawah layar.
class _PdfBar extends StatelessWidget {
  final bool includeDetails;
  final ValueChanged<bool>? onIncludeDetails;
  final bool building;
  final VoidCallback? onBuild;

  const _PdfBar({
    required this.includeDetails,
    required this.onIncludeDetails,
    required this.building,
    required this.onBuild,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: AppTheme.cardBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includeDetails,
                  onChanged: onIncludeDetails,
                  title: Text(
                    'Sertakan rincian transaksi',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: building ? null : onBuild,
                    icon: building
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : const Icon(Icons.picture_as_pdf_rounded, size: 20),
                    label: Text(building ? 'Menyusun PDF...' : 'Buat PDF'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Kartu pesan pengganti isi laporan.
class _Message extends StatelessWidget {
  final Widget child;

  const _Message({required this.child});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: EdgeInsets.zero,
        child: SizedBox(width: double.infinity, child: child),
      );
}
