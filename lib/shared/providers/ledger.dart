import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tally/core/services/drive_sync_service.dart';
import 'package:tally/features/budgets/presentation/providers/budget_providers.dart';
import 'package:tally/features/categories/presentation/providers/category_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/features/wallets/presentation/providers/wallet_providers.dart';

/// Perubahan yang ditolak dengan alasan yang siap ditampilkan ke pengguna.
class LedgerException implements Exception {
  const LedgerException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Membaca ulang semua angka di layar dari database. Nama dompet, kategori, dan kuota ikut
/// tampil di daftar transaksi, jadi semuanya dimuat ulang apa pun yang berubah.
void reloadLedger(Ref ref) {
  final container = ref.container;
  container.read(transactionsVersionProvider.notifier).state++;
  container
    ..invalidate(walletsProvider)
    ..invalidate(categoriesProvider)
    ..invalidate(budgetsProvider)
    ..invalidate(transactionsProvider);
}

mixin LedgerNotifier<T> on AsyncNotifier<T> {
  /// Dipanggil setelah pengguna mengubah data: memuat ulang layar dan menjadwalkan sinkron.
  Future<void> commitChange() async {
    reloadLedger(ref);
    DriveSyncService.instance.triggerBackgroundSync();
    await refresh();
  }

  /// Menunggu data terbaru. Jika gagal dimuat, kegagalannya sudah ada di state.
  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {}
  }
}
