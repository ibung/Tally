import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/core/utils/rupiah_input_formatter.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';
import 'package:tally/features/wallets/presentation/widgets/wallet_card.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class WalletFormSheet extends ConsumerStatefulWidget {
  final WalletModel? initialWallet;

  const WalletFormSheet({super.key, this.initialWallet});

  static Future<void> show(BuildContext context, {WalletModel? wallet}) =>
      showAppSheet<void>(context, builder: (_) => WalletFormSheet(initialWallet: wallet));

  @override
  ConsumerState<WalletFormSheet> createState() => _WalletFormSheetState();
}

class _WalletFormSheetState extends ConsumerState<WalletFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late String _type;

  /// Saldo terbaru dompet yang diedit. 0 untuk dompet baru.
  late int _balance;

  /// Saldo yang diminta pengguna saat mengedit. Null selama saldonya tidak diubah, sehingga
  /// ganti nama tidak pernah membuat koreksi.
  int? _target;

  bool _isLoading = false;
  String? _error;

  bool get _isEdit => widget.initialWallet != null;

  @override
  void initState() {
    super.initState();
    final wallet = widget.initialWallet;
    _name = TextEditingController(text: wallet?.name);
    _type = wallet?.type ?? 'cash';
    _balance = _latestBalance(ref.read(walletsProvider)) ?? wallet?.currentBalance ?? 0;
    _amount = TextEditingController(text: _isEdit ? CurrencyFormatter.format(_balance) : '');
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  int? _latestBalance(AsyncValue<List<WalletModel>> wallets) => wallets.valueOrNull
      ?.where((w) => w.id == widget.initialWallet?.id)
      .firstOrNull
      ?.currentBalance;

  /// Sinkron bisa mengubah saldo selagi form terbuka. Kolom yang belum disentuh ikut berubah;
  /// yang sudah diisi tetap, dan selisihnya dihitung ulang.
  void _onWalletsChanged(AsyncValue<List<WalletModel>> wallets) {
    final latest = _latestBalance(wallets);
    if (latest == null || latest == _balance) return;
    setState(() {
      _balance = latest;
      if (_target == null) _amount.text = CurrencyFormatter.format(latest);
      if (_target == latest) _target = null;
    });
  }

  void _onAmountChanged(String text) {
    final value = CurrencyFormatter.parseInt(text);
    setState(() => _target = value == _balance ? null : value);
  }

  Future<void> _submit() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final notifier = ref.read(walletsProvider.notifier);
    final id = widget.initialWallet?.id;
    final name = _name.text.trim();
    try {
      if (id == null) {
        await notifier.createWallet(
          name: name,
          type: _type,
          openingBalance: CurrencyFormatter.parseInt(_amount.text),
        );
      } else {
        await notifier.updateWallet(id: id, name: name, type: _type, targetBalance: _target);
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
    if (_isEdit) ref.listen(walletsProvider, (_, next) => _onWalletsChanged(next));
    final target = _target;

    return Form(
      key: _formKey,
      child: SheetFrame(
        title: _isEdit ? 'Edit Dompet' : 'Tambah Dompet Baru',
        icon: Visuals.walletIcon(_type),
        color: _isEdit
            ? ref.watch(walletSwatchesProvider).colorOf(context, widget.initialWallet!.id)
            : null,
        error: _error,
        footer: SubmitButton(
          label: _isEdit ? 'Simpan Perubahan' : 'Buat Dompet',
          loading: _isLoading,
          onPressed: _submit,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FieldLabel('Nama dompet'),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: 'Contoh: BCA, GoPay'),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Nama dompet tidak boleh kosong' : null,
            ),
            const SizedBox(height: 20),
            const FieldLabel('Jenis dompet'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final MapEntry(key: type, value: label) in walletTypeLabels.entries)
                  PillChoice(
                    label: label,
                    icon: Visuals.walletIcon(type),
                    selected: _type == type,
                    onTap: () => setState(() => _type = type),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FieldLabel(
              _isEdit ? 'Saldo sekarang' : 'Saldo awal',
              hint: _isEdit ? 'Ubah hanya kalau tidak cocok dengan uangmu yang sebenarnya.' : null,
            ),
            TextFormField(
              controller: _amount,
              keyboardType: TextInputType.numberWithOptions(signed: _isEdit),
              inputFormatters: [RupiahInputFormatter(allowNegative: _isEdit)],
              onChanged: _isEdit ? _onAmountChanged : null,
              // Keterangan koreksi di bawah kolom ikut terlihat di atas keyboard.
              scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
              style: AppTheme.amount(18, AppTheme.textPrimary(context)),
              decoration: const InputDecoration(hintText: 'Rp 0'),
            ),
            if (target != null) _CorrectionNote(difference: target - _balance),
          ],
        ),
      ),
    );
  }
}

/// Memberi tahu sebelum disimpan bahwa mengubah saldo mencatat sebuah transaksi.
class _CorrectionNote extends StatelessWidget {
  final int difference;

  const _CorrectionNote({required this.difference});

  @override
  Widget build(BuildContext context) {
    final up = difference > 0;
    final color = up ? AppTheme.income(context) : AppTheme.expense(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, color),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(up ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Saldo ${up ? 'naik' : 'turun'} ${CurrencyFormatter.format(difference.abs())}. '
              'Selisihnya dicatat hari ini sebagai "Koreksi Saldo".',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textPrimary(context)),
            ),
          ),
        ],
      ),
    );
  }
}
