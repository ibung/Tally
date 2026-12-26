import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/theme/swatches.dart';
import 'package:tally/core/theme/visuals.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/providers/ledger.dart';
import 'package:tally/shared/providers/visual_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

class CategoryFormSheet extends ConsumerStatefulWidget {
  final CategoryModel? initialCategory;
  final CategoryType? defaultType;

  const CategoryFormSheet({super.key, this.initialCategory, this.defaultType});

  static Future<void> show(
    BuildContext context, {
    CategoryModel? category,
    CategoryType? defaultType,
  }) =>
      showAppSheet<void>(
        context,
        builder: (_) => CategoryFormSheet(initialCategory: category, defaultType: defaultType),
      );

  @override
  ConsumerState<CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends ConsumerState<CategoryFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialCategory?.name);
  late CategoryType _type =
      widget.initialCategory?.type ?? widget.defaultType ?? CategoryType.expense;
  late String _icon = widget.initialCategory?.icon ?? 'other';
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Warna kategori ini setelah disimpan. Kategori lama tetap memakai warnanya sendiri; yang baru
  /// mendapat warna khas ikonnya, atau warna lain jika sudah dipakai kategori lain.
  Swatch _swatch(Map<String, Swatch> swatches, List<CategoryModel> all) {
    final initial = widget.initialCategory;
    if (initial != null && initial.type == _type) return swatches[initial.id] ?? Swatches.neutral;
    return Swatches.assign([
      for (final c in all)
        if (c.type == _type) (id: c.id, hex: swatches[c.id]?.hex, preferred: null),
      (id: '', hex: null, preferred: Visuals.categorySwatch(_icon)),
    ])['']!;
  }

  Future<void> _submit() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final notifier = ref.read(categoriesProvider.notifier);
    final initial = widget.initialCategory;
    final name = _name.text.trim();
    try {
      if (initial == null) {
        await notifier.createCategory(name: name, type: _type, icon: _icon);
      } else {
        await notifier.updateCategory(
          id: initial.id,
          name: name,
          type: _type,
          icon: _icon,
          // Tanpa warna yang disimpan, mengganti ikon ikut mengganti warna yang sudah dikenal.
          color: _icon != initial.icon && _type == initial.type
              ? ref.read(categorySwatchesProvider)[initial.id]?.hex
              : null,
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
    final isEdit = widget.initialCategory != null;
    final color = _swatch(
      ref.watch(categorySwatchesProvider),
      ref.watch(categoriesProvider).valueOrNull ?? const [],
    ).of(Theme.of(context).brightness);

    return Form(
      key: _formKey,
      child: SheetFrame(
        title: isEdit ? 'Edit Kategori' : 'Tambah Kategori Baru',
        icon: CategoryIconHelper.getIcon(_icon),
        color: color,
        error: _error,
        footer: SubmitButton(
          label: isEdit ? 'Simpan Perubahan' : 'Buat Kategori',
          loading: _isLoading,
          onPressed: _submit,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedTabs<CategoryType>(
              items: [
                (
                  value: CategoryType.expense,
                  label: 'Pengeluaran',
                  icon: Icons.arrow_upward_rounded,
                  color: AppTheme.expense(context),
                ),
                (
                  value: CategoryType.income,
                  label: 'Pemasukan',
                  icon: Icons.arrow_downward_rounded,
                  color: AppTheme.income(context),
                ),
              ],
              value: _type,
              onChanged: (type) => setState(() {
                _type = type;
                _error = null;
              }),
            ),
            const SizedBox(height: 20),
            const FieldLabel('Nama kategori'),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(hintText: 'Contoh: Kopi, Langganan, Jajan'),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              validator: (value) => (value ?? '').trim().isEmpty ? 'Nama kategori tidak boleh kosong' : null,
            ),
            const SizedBox(height: 20),
            const FieldLabel('Ikon'),
            _IconPicker(
              selected: _icon,
              selectedColor: color,
              onChanged: (icon) => setState(() => _icon = icon),
            ),
          ],
        ),
      ),
    );
  }
}

/// Semua ikon dalam warna khasnya. Yang terpilih memakai warna yang benar-benar akan didapat.
class _IconPicker extends StatelessWidget {
  final String selected;
  final Color selectedColor;
  final ValueChanged<String> onChanged;

  const _IconPicker({
    required this.selected,
    required this.selectedColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return GridView.extent(
      maxCrossAxisExtent: 62,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      padding: EdgeInsets.zero,
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final item in CategoryIconHelper.availableIcons)
          Semantics(
            button: true,
            selected: item.key == selected,
            label: item.label,
            child: InkWell(
              onTap: () => onChanged(item.key),
              borderRadius: BorderRadius.circular(18),
              child: IconTile(
                icon: item.icon,
                size: 52,
                filled: item.key == selected,
                color: item.key == selected
                    ? selectedColor
                    : Swatches.byKey(Visuals.categorySwatch(item.key) ?? '').of(brightness),
              ),
            ),
          ),
      ],
    );
  }
}
