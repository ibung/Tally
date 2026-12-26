import 'package:flutter/material.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/categories/presentation/helpers/category_icon_helper.dart';
import 'package:tally/shared/models/category_model.dart';
import 'package:tally/shared/widgets/ui.dart';

enum CategoryAction { edit, toggleArchive, delete }

/// Menu satu kategori. Hanya mengembalikan pilihan; layar yang menjalankannya.
class CategoryOptionsSheet extends StatelessWidget {
  final CategoryModel category;
  final Color color;

  const CategoryOptionsSheet({super.key, required this.category, required this.color});

  static Future<CategoryAction?> show(
    BuildContext context, {
    required CategoryModel category,
    required Color color,
  }) =>
      showAppSheet<CategoryAction>(
        context,
        builder: (_) => CategoryOptionsSheet(category: category, color: color),
      );

  @override
  Widget build(BuildContext context) {
    final type = category.type == CategoryType.expense ? 'pengeluaran' : 'pemasukan';
    return SheetFrame(
      title: category.name,
      subtitle: 'Kategori $type${category.isArchived ? ', diarsipkan' : ''}',
      icon: CategoryIconHelper.getIcon(category.icon),
      color: color,
      child: Column(
        children: [
          _Option(
            action: CategoryAction.edit,
            icon: Icons.edit_rounded,
            color: AppTheme.accent(context),
            title: 'Edit Kategori',
            subtitle: 'Ubah nama atau ikonnya',
          ),
          if (category.isArchived)
            _Option(
              action: CategoryAction.toggleArchive,
              icon: Icons.unarchive_rounded,
              color: AppTheme.income(context),
              title: 'Pulihkan Kategori',
              subtitle: 'Pakai lagi saat mencatat transaksi',
            )
          else
            _Option(
              action: CategoryAction.toggleArchive,
              icon: Icons.archive_rounded,
              color: AppTheme.warning(context),
              title: 'Arsipkan Kategori',
              subtitle: 'Sembunyikan saat mencatat transaksi',
            ),
          _Option(
            action: CategoryAction.delete,
            icon: Icons.delete_rounded,
            color: AppTheme.error(context),
            title: 'Hapus Kategori',
            subtitle: 'Transaksinya tetap ada, tanpa kategori',
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  final CategoryAction action;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  const _Option({
    required this.action,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: IconTile(icon: icon, color: color, size: 42),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: action == CategoryAction.delete ? color : AppTheme.textPrimary(context),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
        ),
        onTap: () => Navigator.pop(context, action),
      );
}
