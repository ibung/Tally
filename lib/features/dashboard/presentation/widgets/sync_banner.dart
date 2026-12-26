import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/features/sync/presentation/widgets/sync_account_sheet.dart';
import 'package:tally/shared/widgets/ui.dart';

/// Ajakan mencadangkan data, hanya untuk yang belum masuk dengan akun Google.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tunggu data akun selesai dibaca, supaya ajakan ini tidak berkedip tiap aplikasi dibuka.
    final account = ref.watch(cachedGoogleUserProvider);
    final loggedIn =
        ref.watch(googleUserProvider).valueOrNull != null || account.valueOrNull?['email'] != null;
    if (!account.hasValue || loggedIn) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        onTap: () => SyncAccountSheet.show(context),
        child: Row(
          children: [
            IconTile(icon: Icons.cloud_upload_rounded, color: AppTheme.accent(context), size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cadangkan ke Google Drive',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                  Text(
                    'Supaya datamu aman kalau HP hilang atau rusak',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context)),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary(context)),
          ],
        ),
      ),
    );
  }
}
