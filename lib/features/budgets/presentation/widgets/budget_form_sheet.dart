import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/core/utils/rupiah_input_formatter.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class BudgetFormSheet extends ConsumerStatefulWidget {
  final DailyBudgetModel? initialBudget;

  const BudgetFormSheet({super.key, this.initialBudget});

  static Future<void> show(BuildContext context, {DailyBudgetModel? budget}) =>
      showAppSheet<void>(context, builder: (_) => BudgetFormSheet(initialBudget: budget));

  @override
  ConsumerState<BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends ConsumerState<BudgetFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _limit;
  late BudgetPeriod _period;
  late DateTime _dailyStart;
  bool _isLoading = false;
  String? _error;

  static const _suggestions = {
    BudgetPeriod.daily: [
      'Makan',
      'Kopi & Jajan',
      'Transportasi',
      'Bensin',
      'Belanja Harian',
    ],
    BudgetPeriod.monthly: [
      'Biaya Hidup Bulanan',
      'Belanja Bulanan',
      'Kuota Bulanan',
      'Tagihan & Langganan',
    ],
  };

  bool get _isDaily => _period == BudgetPeriod.daily;

  @override
  void initState() {
    super.initState();
    final budget = widget.initialBudget;
    _name = TextEditingController(text: budget?.name);
    _limit = TextEditingController(
      text: budget == null || budget.limit <= 0 ? '' : CurrencyFormatter.format(budget.limit),
    );
    _period = budget?.period ?? BudgetPeriod.daily;
    _dailyStart = switch (budget) {
      null => ref.read(todayProvider),
      // Kuota bulanan berlaku sebulan penuh, jadi versi hariannya mulai dari tanggal 1.
      _ when budget.isMonthly => _firstOfMonth(_startOf(budget)),
      _ => _startOf(budget),
    };
  }

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  DateTime _startOf(DailyBudgetModel budget) =>
      DateTime.tryParse(budget.baseStartDate ?? budget.startDate) ?? ref.read(todayProvider);

  static DateTime _firstOfMonth(DateTime date) => DateTime(date.year, date.month, 1);

  /// Kuota bulanan mulai tanggal 1 bulan ini. Yang sudah berjalan tidak digeser, supaya rencana
  /// bulan-bulan lalu tidak hilang.
  DateTime get _startToSave {
    if (_isDaily) return _dailyStart;
    final thisMonth = _firstOfMonth(ref.read(todayProvider));
    final budget = widget.initialBudget;
    if (budget == null || budget.isDaily) return thisMonth;
    final start = _startOf(budget);
    return start.isAfter(thisMonth) ? thisMonth : start;
  }

  Future<void> _pickDailyStart() async {
    final today = ref.read(todayProvider);
    final first = DateTime(2020);
    final last = DateTime(today.year + 1, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dailyStart,
      firstDate: _dailyStart.isBefore(first) ? _dailyStart : first,
      lastDate: _dailyStart.isAfter(last) ? _dailyStart : last,
    );
    if (picked != null && mounted) setState(() => _dailyStart = picked);
  }

  Future<void> _submit() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final notifier = ref.read(budgetsProvider.notifier);
    final id = widget.initialBudget?.id;
    final name = _name.text.trim();
    final limit = CurrencyFormatter.parseInt(_limit.text);
    final start = DateFormatter.toLocalDate(_startToSave);
    try {
      if (id == null) {
        await notifier.createBudget(name: name, dailyLimit: limit, period: _period, startDate: start);
      } else {
        await notifier.updateBudget(
          id: id,
          name: name,
          dailyLimit: limit,
          period: _period,
          startDate: start,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e is LedgerException ? e.message : 'Gagal menyimpan. Coba lagi.';
      });
      return;
    }
    // _isLoading tetap true: tombol masih bisa diketuk selama lembar bergerak menutup.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final budget = widget.initialBudget;

    return Form(
      key: _formKey,
      child: SheetFrame(
        title: budget == null ? 'Tambah Kuota' : 'Edit Kuota',
        icon: budget == null ? Icons.pie_chart_rounded : Visuals.budget(budget.name).icon,
        color: budget == null
            ? null
            : ref.watch(budgetSwatchesProvider).colorOf(context, budget.id),
        error: _error,
        footer: SubmitButton(
          label: budget == null ? 'Buat Kuota' : 'Simpan Perubahan',
          loading: _isLoading,
          onPressed: _submit,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedTabs<BudgetPeriod>(
              items: const [
                (value: BudgetPeriod.daily, label: 'Harian', icon: Icons.today_rounded, color: null),
                (
                  value: BudgetPeriod.monthly,
                  label: 'Bulanan',
                  icon: Icons.calendar_month_rounded,
                  color: null,
                ),
              ],
              value: _period,
              onChanged: (p) => setState(() => _period = p),
            ),
            const SizedBox(height: 10),
            Text(
              _isDaily
                  ? 'Batasnya berlaku per hari. Sisa hari ini tidak menambah jatah besok.'
                  : 'Dihitung dari tanggal 1 sampai akhir bulan, lalu mulai lagi dari nol.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppTheme.textSecondary(context),
              ),
            ),
            const SizedBox(height: 20),
            const FieldLabel('Nama kuota'),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: _isDaily ? 'Contoh: Makan siang' : 'Contoh: Kos',
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Nama kuota tidak boleh kosong' : null,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final s in _suggestions[_period]!)
                  ActionChip(
                    avatar: Icon(Visuals.budget(s).icon, color: AppTheme.accent(context)),
                    label: Text(s),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary(context),
                    ),
                    backgroundColor: AppTheme.subtleBg(context),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onPressed: () => _name.text = s,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FieldLabel(_isDaily ? 'Batas per hari' : 'Batas per bulan'),
            TextFormField(
              controller: _limit,
              keyboardType: TextInputType.number,
              inputFormatters: const [RupiahInputFormatter()],
              style: AppTheme.amount(18, AppTheme.textPrimary(context)),
              decoration: InputDecoration(hintText: _isDaily ? 'Rp 50.000' : 'Rp 2.500.000'),
              validator: (v) => CurrencyFormatter.parseInt(v ?? '') <= 0
                  ? 'Batas kuota harus lebih besar dari 0'
                  : null,
            ),
            // Kuota bulanan selalu mengikuti bulan kalender, jadi tidak punya tanggal mulai.
            if (_isDaily) ...[
              const SizedBox(height: 20),
              const FieldLabel(
                'Mulai dihitung',
                hint: 'Rencana bulan pertama = batas per hari x jumlah hari sejak tanggal ini.',
              ),
              _DateField(date: _dailyStart, onTap: _isLoading ? null : _pickDailyStart),
            ],
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final DateTime date;
  final VoidCallback? onTap;

  const _DateField({required this.date, required this.onTap});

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
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.calendar_today_rounded, size: 18, color: AppTheme.accent(context)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      DateFormatter.formatDate(date),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
