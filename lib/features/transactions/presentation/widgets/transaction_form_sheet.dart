import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/categories/presentation/widgets/category_form_sheet.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_fields.dart';
import 'package:tally/features/transactions/presentation/widgets/transaction_form_rules.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/shared/models/budget_model.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/today_provider.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Kuota beserta pemakaiannya pada tanggal lokal transaksi, bukan tanggal yang sedang dibuka
/// di Beranda atau Kuota.
final _budgetsOnDateProvider =
    FutureProvider.autoDispose.family<List<DailyBudgetModel>, String>((ref, localDate) {
  ref.watch(transactionsVersionProvider);
  return ref.read(budgetRepositoryProvider).getAll(includeInactive: true, forLocalDate: localDate);
});

class TransactionFormSheet extends ConsumerStatefulWidget {
  final TransactionModel? initialTransaction;

  /// Waktu awal transaksi baru.
  final DateTime? initialDate;

  static int _openCount = 0;

  /// Apakah form catat sedang tampil di mana pun dalam aplikasi
  static bool get isOpen => _openCount > 0;

  const TransactionFormSheet({
    super.key,
    this.initialTransaction,
    this.initialDate,
  });

  /// [date] hanya menentukan harinya. Jamnya selalu jam saat form dibuka.
  static Future<void> show(
    BuildContext context, {
    TransactionModel? transaction,
    DateTime? date,
  }) {
    final now = DateTime.now();
    return showAppSheet<void>(
      context,
      builder: (context) => TransactionFormSheet(
        initialTransaction: transaction,
        initialDate: withTimeOf(date ?? now, now),
      ),
    );
  }

  @override
  ConsumerState<TransactionFormSheet> createState() => _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late TransactionType _type;
  late DateTime _occurredAt;

  // Yang dipilih pengguna. Isinya bisa sudah dihapus (sinkron) selama form terbuka, jadi yang
  // tampil dan disimpan selalu lewat getter di bawah.
  String? _walletId; // untuk transfer: dompet asal
  String? _destinationId;
  String? _budgetId;
  final _categoryIds = <TransactionType, String?>{};

  bool _isLoading = false;
  String? _error;

  TransactionModel? get _old => widget.initialTransaction;
  bool get _isTransfer => _type == TransactionType.transfer;

  /// Koreksi saldo dibuat dari form dompet: tanpa kategori dan kuota, catatannya tetap.
  bool get _isCorrection => _old?.isCorrection ?? false;

  // build() berlangganan ke ketiga daftar ini; di tempat lain cukup dibaca.
  List<WalletModel> get _wallets => ref.read(walletsProvider).valueOrNull ?? const [];
  List<CategoryModel> get _categories => ref.read(categoriesProvider).valueOrNull ?? const [];
  List<DailyBudgetModel> get _budgets => ref.read(budgetsProvider).valueOrNull ?? const [];

  WalletModel? _walletOf(String? id) => _wallets.where((w) => w.id == id).firstOrNull;

  /// Dompet aktif pertama, hanya untuk transaksi baru. Saat mengedit, dompet yang kosong harus
  /// dipilih sendiri supaya saldo dompet lain tidak berubah diam-diam.
  WalletModel? _defaultWallet({String? except}) => _old != null
      ? null
      : _wallets.where((w) => !w.isArchived && w.id != except).firstOrNull;

  WalletModel? get _wallet => _walletId == null ? _defaultWallet() : _walletOf(_walletId);

  WalletModel? get _destination {
    final sourceId = _wallet?.id;
    if (_destinationId == null) return _defaultWallet(except: sourceId);
    return _destinationId == sourceId ? null : _walletOf(_destinationId);
  }

  CategoryModel? get _category => _categories.where((c) => c.id == _categoryIds[_type]).firstOrNull;
  DailyBudgetModel? get _budget => _budgets.where((b) => b.id == _budgetId).firstOrNull;

  CategoryType get _categoryType =>
      _type == TransactionType.income ? CategoryType.income : CategoryType.expense;

  @override
  void initState() {
    super.initState();
    TransactionFormSheet._openCount++;
    final tx = _old;
    _type = tx?.type ?? TransactionType.expense;
    _occurredAt = tx?.occurredAt ?? widget.initialDate ?? DateTime.now();
    _amountController = TextEditingController(
      text: tx == null ? '' : CurrencyFormatter.format(tx.amount),
    );
    _noteController = TextEditingController(text: tx?.note ?? '');
    _walletId = tx?.walletId ?? tx?.sourceWalletId;
    _destinationId = tx?.destinationWalletId;
    _budgetId = tx?.budgetId;
    _categoryIds[_type] = tx?.categoryId;
  }

  @override
  void dispose() {
    TransactionFormSheet._openCount--;
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) => setState(() {
        _error = null;
        change();
      });

  void _pickWallet(String id) => _change(() {
        // Memilih dompet tujuan sebagai asal berarti menukar arahnya.
        if (id == _destinationId) _destinationId = _wallet?.id;
        _walletId = id;
      });

  Future<void> _pickDate(BuildContext context) async {
    final first = DateTime(2020), last = DateTime(2035, 12, 31);
    final current = _occurredAt;
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(first) ? first : (current.isAfter(last) ? last : current),
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    _change(() => _occurredAt = withTimeOf(picked, _occurredAt));
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (picked == null || !mounted) return;
    _change(() => _occurredAt = DateUtils.dateOnly(_occurredAt)
        .add(Duration(hours: picked.hour, minutes: picked.minute)));
  }

  String? _balanceProblem(int amount) {
    final payer = _wallet;
    if (payer == null || _type == TransactionType.income) return null;
    return balanceProblem(payer: payer, amount: amount, old: _old, today: ref.read(todayProvider));
  }

  /// Sisi transfer yang dompetnya sudah dihapus boleh tetap kosong: memilih dompet lain akan
  /// mengubah saldo dompet itu.
  bool _isDeletedSide(String? Function(TransactionModel tx) walletOf) {
    final old = _old;
    return old != null && old.type == TransactionType.transfer && _walletOf(walletOf(old)) == null;
  }

  bool get _sourceDeleted => _isDeletedSide((tx) => tx.sourceWalletId);
  bool get _destinationDeleted => _isDeletedSide((tx) => tx.destinationWalletId);

  /// Alasan transaksi belum bisa disimpan.
  String? _problem(int amount) {
    if (amount <= 0) return 'Nominal transaksi harus lebih besar dari Rp 0';
    if (_isTransfer) {
      if ((_wallet == null && !_sourceDeleted) || (_destination == null && !_destinationDeleted)) {
        return 'Pilih dompet asal dan tujuan transfer';
      }
    } else if (_wallet == null) {
      return 'Pilih dompet yang digunakan';
    }
    final balance = _balanceProblem(amount);
    if (balance != null) return balance;
    if (!_isTransfer && !_isCorrection && _category == null) return 'Kategori wajib dipilih';
    return null;
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    final amount = CurrencyFormatter.parseInt(_amountController.text);
    final problem = _problem(amount);
    if (problem != null) return setState(() => _error = problem);

    setState(() {
      _error = null;
      _isLoading = true;
    });
    final notifier = ref.read(transactionsProvider.notifier);
    final walletId = _isTransfer ? null : _wallet?.id;
    final sourceId = _isTransfer ? _wallet?.id : null;
    final destinationId = _isTransfer ? _destination?.id : null;
    final categoryId = _isTransfer ? null : _category?.id;
    final budgetId = _type == TransactionType.expense ? _budget?.id : null;
    try {
      final old = _old;
      if (old == null) {
        await notifier.createTransaction(
          type: _type,
          amount: amount,
          walletId: walletId,
          sourceWalletId: sourceId,
          destinationWalletId: destinationId,
          categoryId: categoryId,
          budgetId: budgetId,
          occurredAt: _occurredAt,
          note: _noteController.text,
        );
      } else {
        await notifier.updateTransaction(
          id: old.id,
          type: _type,
          amount: amount,
          walletId: walletId,
          sourceWalletId: sourceId,
          destinationWalletId: destinationId,
          categoryId: categoryId,
          budgetId: budgetId,
          occurredAt: _occurredAt,
          note: _noteController.text,
        );
      }
    } catch (e) {
      if (!mounted) return;
      return setState(() {
        _isLoading = false;
        _error = e is LedgerException ? e.message : 'Gagal menyimpan. Coba lagi.';
      });
    }
    // Form bisa sudah ditutup dengan tombol kembali selama menyimpan. Tombol simpan sengaja tetap
    // mati sampai animasi tutup selesai.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
  }

  List<Choice> _walletChoices(BuildContext context, {required String? selected, String? except}) {
    final swatches = ref.watch(walletSwatchesProvider);
    final keep = {selected, _old?.walletId, _old?.sourceWalletId, _old?.destinationWalletId};
    return [
      for (final w in _wallets)
        if (w.id != except && (!w.isArchived || keep.contains(w.id)))
          (
            id: w.id,
            label: w.isArchived ? '${w.name} (arsip)' : w.name,
            detail: CurrencyFormatter.format(w.currentBalance),
            icon: Visuals.walletIcon(w.type),
            color: swatches.colorOf(context, w.id),
          ),
    ];
  }

  List<Choice> _categoryChoices(BuildContext context) {
    final swatches = ref.watch(categorySwatchesProvider);
    final selected = _category?.id;
    return [
      for (final c in _categories)
        if (c.id == selected || c.type == _categoryType && (!c.isArchived || c.id == _old?.categoryId))
          (
            id: c.id,
            label: c.isArchived ? '${c.name} (arsip)' : c.name,
            detail: null,
            icon: CategoryIconHelper.getIcon(c.icon),
            color: swatches.colorOf(context, c.id),
          ),
    ];
  }

  /// [left] berisi sisa tiap kuota pada tanggal transaksi, kosong selama masih dihitung.
  List<Choice> _budgetChoices(BuildContext context, Map<String, int> left) {
    final swatches = ref.watch(budgetSwatchesProvider);
    String detail(DailyBudgetModel b) {
      final amount = left[b.id];
      if (amount == null) return b.period.label;
      return '${b.period.label} · ${amount < 0 ? 'lewat' : 'sisa'} ${CurrencyFormatter.format(amount.abs())}';
    }

    return [
      for (final b in _budgets)
        if (b.isActive || b.id == _budgetId || b.id == _old?.budgetId)
          (
            id: b.id,
            label: b.isActive ? b.name : '${b.name} (nonaktif)',
            detail: detail(b),
            icon: Visuals.budget(b.name).icon,
            color: swatches.colorOf(context, b.id),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(walletsProvider);
    ref.watch(categoriesProvider);
    ref.watch(budgetsProvider);
    ref.watch(todayProvider);

    final look = switch (_type) {
      TransactionType.expense => (icon: Icons.north_east_rounded, color: AppTheme.expense(context)),
      TransactionType.income => (icon: Icons.south_west_rounded, color: AppTheme.income(context)),
      TransactionType.transfer => (icon: Icons.swap_horiz_rounded, color: AppTheme.transfer(context)),
    };
    return Theme(
      data: AppTheme.forAccent(look.color, Theme.of(context).brightness),
      child: SheetFrame(
        title: _old != null ? 'Edit Transaksi' : 'Catat Transaksi',
        icon: look.icon,
        color: look.color,
        error: _error,
        footer: SubmitButton(
          label: _old != null ? 'Simpan Perubahan' : 'Catat Transaksi',
          loading: _isLoading,
          onPressed: _submit,
        ),
        child: AbsorbPointer(absorbing: _isLoading, child: Builder(builder: _buildFields)),
      ),
    );
  }

  Widget _buildFields(BuildContext context) {
    const gap = SizedBox(height: 16);
    final amount = CurrencyFormatter.parseInt(_amountController.text);
    final shortage = _balanceProblem(amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tiga label ini hanya muat utuh sampai sedikit di atas ukuran teks biasa.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: SegmentedTabs<TransactionType>(
            items: [
              for (final type in const [
                TransactionType.expense,
                TransactionType.income,
                TransactionType.transfer,
              ])
                if (!_isCorrection || type != TransactionType.transfer)
                  (value: type, label: type.label, icon: null, color: null),
            ],
            value: _type,
            onChanged: (type) => _change(() => _type = type),
          ),
        ),
        const SizedBox(height: 12),
        AmountField(controller: _amountController, onChanged: (_) => _change(() {})),
        if (shortage != null) ...[
          const SizedBox(height: 10),
          FormNotice(icon: Icons.error_outline_rounded, color: AppTheme.error(context), text: shortage),
        ],
        if (_isCorrection) ...[
          const SizedBox(height: 10),
          FormNotice(
            icon: Icons.tune_rounded,
            color: AppTheme.warning(context),
            text: 'Koreksi saldo tidak memakai kategori dan tidak dihitung ke kuota.',
          ),
        ],
        gap,
        if (_isTransfer)
          ..._transferFields(context)
        else ...[
          if (!_isCorrection) ...[_categoryField(context), gap],
          ChoiceField(
            label: 'Dompet',
            hint: 'Pilih dompet',
            hintIcon: Icons.account_balance_wallet_outlined,
            value: _wallet?.id,
            choices: _walletChoices(context, selected: _wallet?.id),
            onChanged: _pickWallet,
          ),
          if (_type == TransactionType.expense && !_isCorrection) ..._budgetField(context, amount),
        ],
        gap,
        DateTimeFields(
          value: _occurredAt,
          onPickDate: () => _pickDate(context),
          onPickTime: () => _pickTime(context),
        ),
        if (!_isCorrection) ...[
          gap,
          const FieldLabel('Catatan (Opsional)'),
          TextFormField(
            controller: _noteController,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'Contoh: Makan siang nasi padang'),
          ),
        ],
      ],
    );
  }

  List<Widget> _transferFields(BuildContext context) => [
        ChoiceField(
          label: 'Dari Dompet (Sumber)',
          hint: _sourceDeleted ? 'Dompet terhapus' : 'Pilih dompet asal',
          hintIcon: Icons.account_balance_wallet_outlined,
          value: _wallet?.id,
          choices: _walletChoices(context, selected: _wallet?.id),
          onChanged: _pickWallet,
        ),
        const SizedBox(height: 16),
        ChoiceField(
          label: 'Ke Dompet (Tujuan)',
          hint: _destinationDeleted ? 'Dompet terhapus' : 'Pilih dompet tujuan',
          hintIcon: Icons.account_balance_wallet_outlined,
          value: _destination?.id,
          choices: _walletChoices(context, selected: _destination?.id, except: _wallet?.id),
          onChanged: (id) => _change(() => _destinationId = id),
        ),
      ];

  Widget _categoryField(BuildContext context) {
    final choices = _categoryChoices(context);
    void add() => CategoryFormSheet.show(context, defaultType: _categoryType);

    if (choices.isEmpty) {
      return FormNotice(
        icon: Icons.category_outlined,
        color: AppTheme.warning(context),
        text: 'Belum ada kategori ${_type.label.toLowerCase()}. Buat kategori terlebih dahulu.',
        action: ElevatedButton(
          onPressed: add,
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          child: const Text('Buat'),
        ),
      );
    }
    return ChoiceField(
      label: 'Kategori',
      hint: 'Pilih Kategori',
      hintIcon: Icons.category_outlined,
      value: _category?.id,
      choices: choices,
      onChanged: (id) => _change(() => _categoryIds[_type] = id),
      action: TextButton(
        onPressed: add,
        style: TextButton.styleFrom(textStyle: const TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        )),
        child: const Text('+ Tambah Kategori'),
      ),
    );
  }

  List<Widget> _budgetField(BuildContext context, int amount) {
    final localDate = DateFormatter.toLocalDate(_occurredAt);
    final left = {
      for (final b in ref.watch(_budgetsOnDateProvider(localDate)).valueOrNull ?? const <DailyBudgetModel>[])
        b.id: budgetLeft(b, _old, localDate),
    };
    final choices = _budgetChoices(context, left);
    if (choices.isEmpty) return const [];

    final selected = _budget;
    final selectedLeft = left[selected?.id];
    return [
      const SizedBox(height: 16),
      ChoiceField(
        label: 'Kuota (Opsional)',
        hint: 'Tanpa Kuota',
        hintIcon: Icons.pie_chart_outline_rounded,
        value: selected?.id ?? '',
        choices: [
          (
            id: '',
            label: 'Tanpa Kuota',
            detail: null,
            icon: Icons.block_rounded,
            color: AppTheme.textSecondary(context),
          ),
          ...choices,
        ],
        onChanged: (id) => _change(() => _budgetId = id.isEmpty ? null : id),
      ),
      if (selected != null && selectedLeft != null && amount > selectedLeft) ...[
        const SizedBox(height: 10),
        FormNotice(
          icon: Icons.warning_amber_rounded,
          color: AppTheme.warning(context),
          text: 'Nominal ini melebihi sisa kuota "${selected.name}" '
              '(${CurrencyFormatter.format(math.max(0, selectedLeft))}). Transaksi tetap dapat disimpan.',
        ),
      ],
    ];
  }
}
