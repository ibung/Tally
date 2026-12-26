import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tally/core/services/google_auth_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/core/utils/formatters.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/shared/widgets/ui.dart';

final _count = NumberFormat.decimalPattern('id_ID');

/// Akun Google dan keadaan cadangan: apakah datanya sudah aman, dan apa yang bisa dilakukan.
class SyncAccountSheet extends ConsumerWidget {
  const SyncAccountSheet({super.key});

  static Future<void> show(BuildContext context) =>
      showAppSheet<void>(context, builder: (_) => const SyncAccountSheet());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final notifier = ref.read(syncProvider.notifier);
    final online = ref.watch(isOnlineProvider);
    final user = GoogleAuthService.instance.currentUser;
    final cached = ref.watch(cachedGoogleUserProvider).valueOrNull;
    final email = user?.email ?? cached?['email'];

    if (email == null) {
      return SheetFrame(
        title: 'Cadangan data',
        icon: Icons.cloud_upload_rounded,
        error: sync.error,
        footer: SubmitButton(
          label: 'Masuk dengan akun Google',
          loading: sync.isSyncing,
          onPressed: notifier.signIn,
        ),
        child: const _Invitation(),
      );
    }

    // Akun berbeda dan sesi berakhir sudah dijelaskan di kartu status.
    final explained = sync.needsAccountChoice || sync.needsReconnect;
    return SheetFrame(
      title: 'Cadangan data',
      icon: Icons.cloud_sync_rounded,
      error: explained ? null : sync.error,
      footer: sync.needsAccountChoice
          ? null
          : SubmitButton(
              label: sync.needsReconnect ? 'Hubungkan ulang Google' : 'Sinkronkan sekarang',
              loading: sync.isSyncing,
              // Setelah login ulang, sinkron berjalan sendiri.
              onPressed: sync.needsReconnect ? notifier.signIn : notifier.syncNow,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatusCard(sync: sync, online: online),
          if (sync.needsAccountChoice) ...[
            const SizedBox(height: 12),
            _AccountChoice(sync: sync, notifier: notifier),
          ],
          const SizedBox(height: 12),
          _AccountCard(
            email: email,
            name: user?.displayName ?? cached?['name'],
            photoUrl: user?.photoUrl ?? cached?['photo'],
          ),
          const SizedBox(height: 12),
          _Details(sync: sync),
          if (!sync.needsAccountChoice) ...[
            const SizedBox(height: 12),
            AppCard(
              color: AppTheme.subtleBg(context),
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  _Option(
                    icon: Icons.logout_rounded,
                    title: 'Keluar dari akun Google',
                    subtitle: 'Pencadangan berhenti, catatanmu tetap di HP ini',
                    onTap: sync.isSyncing ? null : () => _signOut(context, notifier, sync),
                  ),
                  _Option(
                    icon: Icons.settings_backup_restore_rounded,
                    destructive: true,
                    title: 'Pulihkan dari cadangan',
                    subtitle: 'Hapus data di HP ini, ganti dengan isi Google Drive',
                    onTap: sync.isSyncing
                        ? null
                        : () => _restore(context, notifier, sync,
                            mergeLabel: 'Sinkronkan sekarang'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Future<void> _signOut(BuildContext context, SyncNotifier notifier, SyncState sync) async {
    const kept = 'Pencadangan otomatis berhenti di HP ini. Catatanmu tetap ada di HP ini, dan '
        'cadangan di Google Drive tidak dihapus.';
    const pending = 'Masih ada perubahan yang belum dicadangkan. Kalau mau menyimpannya ke '
        'Google Drive, sinkronkan dulu sebelum keluar.';
    final confirmed = await confirmDialog(
      context,
      title: 'Keluar dari akun Google?',
      message: sync.hasPending ? '$kept\n\n$pending' : kept,
      confirmLabel: 'Ya, keluar',
    );
    if (confirmed) await notifier.signOut();
  }
}

/// [mergeLabel] adalah tombol yang menggabungkan data tanpa menghapus apa pun.
Future<void> _restore(
  BuildContext context,
  SyncNotifier notifier,
  SyncState sync, {
  required String mergeLabel,
}) async {
  final confirmed = await confirmDialog(
    context,
    title: 'Ganti data di HP ini?',
    message: '${_count.format(sync.localTxCount)} transaksi di HP ini, beserta semua dompet, kategori, dan '
        'kuotanya, akan dihapus lalu diganti dengan cadangan terbaru di Google Drive.\n\n'
        'Perubahan yang belum dicadangkan ikut hilang dan tidak bisa dikembalikan. Cadangan di '
        'Google Drive dan pengaturan aplikasi tidak berubah.\n\n'
        'Kalau mau menggabungkan tanpa menghapus, pilih Batal lalu "$mergeLabel".',
    confirmLabel: 'Hapus dan ganti',
  );
  if (confirmed) await notifier.restoreNow();
}

/// Jawaban atas pertanyaan utama: datanya sudah aman atau belum.
class _StatusCard extends StatelessWidget {
  final SyncState sync;
  final bool online;

  const _StatusCard({required this.sync, required this.online});

  (IconData, Color, String, String) _status(BuildContext context) {
    final good = AppTheme.income(context);
    final waiting = AppTheme.warning(context);
    final bad = AppTheme.error(context);

    if (sync.isSyncing) {
      return (
        Icons.sync_rounded,
        AppTheme.accent(context),
        'Sedang menyinkronkan',
        'Tunggu sebentar, datamu sedang dicocokkan dengan Google Drive.',
      );
    }
    if (sync.needsAccountChoice) {
      return (
        Icons.switch_account_rounded,
        waiting,
        'Akunnya berbeda',
        '${sync.error ?? 'Data di HP ini milik akun Google lain.'} Pilih dulu datanya mau '
            'diapakan. Sebelum itu, tidak ada yang dikirim atau dihapus.',
      );
    }
    if (sync.needsReconnect) {
      return (
        Icons.link_off_rounded,
        bad,
        'Perlu masuk lagi',
        sync.error ?? 'Sesi Google berakhir. Hubungkan ulang supaya datamu dicadangkan lagi.',
      );
    }
    if (!online) {
      return (
        Icons.wifi_off_rounded,
        waiting,
        'Lagi offline',
        'Catatanmu tersimpan di HP ini dan dicadangkan otomatis saat ada internet.',
      );
    }
    if (sync.error != null) {
      return (
        Icons.cloud_off_rounded,
        bad,
        'Pencadangan gagal',
        'Catatanmu tetap tersimpan di HP ini.',
      );
    }
    if (sync.lastSyncTime == null) {
      return (
        Icons.cloud_upload_rounded,
        waiting,
        'Belum pernah dicadangkan',
        'Datamu baru ada di HP ini. Sinkronkan sekali untuk menyimpannya ke Google Drive.',
      );
    }
    if (sync.hasPending) {
      return (
        Icons.cloud_upload_rounded,
        waiting,
        'Ada yang belum dicadangkan',
        'Perubahan terakhir baru ada di HP ini dan dicadangkan otomatis sebentar lagi.',
      );
    }
    return (
      Icons.cloud_done_rounded,
      good,
      'Datamu aman',
      'Semua catatan di HP ini sudah tersimpan di Google Drive.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color, title, message) = _status(context);
    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: AppTheme.subtleBg(context),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Data HP ini milik akun Google lain. Tidak ada yang disinkronkan sampai pengguna memilih.
class _AccountChoice extends StatelessWidget {
  static const _mergeLabel = 'Gabungkan dengan akun ini';

  final SyncState sync;
  final SyncNotifier notifier;

  const _AccountChoice({required this.sync, required this.notifier});

  @override
  Widget build(BuildContext context) {
    final busy = sync.isSyncing;
    return AppCard(
      color: AppTheme.subtleBg(context),
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          _Option(
            icon: Icons.merge_rounded,
            title: _mergeLabel,
            subtitle: 'Data di HP ini dan di akun ini jadi satu',
            onTap: busy ? null : () => notifier.syncNow(acceptAccount: true),
          ),
          _Option(
            icon: Icons.logout_rounded,
            title: 'Batal dan keluar dari akun ini',
            subtitle: 'Data di HP ini tidak berubah',
            onTap: busy ? null : notifier.signOut,
          ),
          _Option(
            icon: Icons.settings_backup_restore_rounded,
            destructive: true,
            title: 'Pakai data dari akun ini saja',
            subtitle: 'Data di HP ini dihapus dan diganti',
            onTap: busy ? null : () => _restore(context, notifier, sync, mergeLabel: _mergeLabel),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  final String email;
  final String? name;
  final String? photoUrl;

  const _AccountCard({required this.email, required this.name, required this.photoUrl});

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accent(context);
    final title = (name ?? '').trim().isEmpty ? 'Akun Google' : name!.trim();
    final photo = photoUrl == null ? null : NetworkImage(photoUrl!);
    return AppCard(
      color: AppTheme.subtleBg(context),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: AppTheme.tint(context, accent),
            foregroundImage: photo,
            // Tanpa internet fotonya gagal dimuat; huruf awalnya yang tampil.
            onForegroundImageError: photo == null ? null : (_, __) {},
            child: Text(
              title.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: accent),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  final SyncState sync;

  const _Details({required this.sync});

  static String _size(int bytes) {
    final kb = bytes / 1024;
    final text = kb < 1024 ? '${kb.toStringAsFixed(1)} KB' : '${(kb / 1024).toStringAsFixed(1)} MB';
    return text.replaceAll('.', ',');
  }

  @override
  Widget build(BuildContext context) {
    final last = sync.lastSyncTime;
    final backup = sync.remoteBackup;
    final size = backup?.sizeBytes;
    return AppCard(
      color: AppTheme.subtleBg(context),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          _DetailRow(
            'Terakhir sinkron',
            last == null
                ? 'Belum pernah'
                : '${DateFormatter.formatDate(last)}, ${DateFormatter.formatTime(last)}',
          ),
          _DetailRow('Belum dicadangkan', sync.hasPending ? 'Ada perubahan' : 'Tidak ada'),
          _DetailRow('Data di HP ini', '${_count.format(sync.localTxCount)} transaksi'),
          // Cadangan baru diperiksa setelah sinkron dari tombol; sebelum itu belum diketahui.
          if (sync.isChecking || backup != null)
            _DetailRow(
              'Cadangan di Google Drive',
              backup == null
                  ? 'Memeriksa...'
                  : !backup.exists
                      ? 'Belum ada'
                      : size == null
                          ? 'Ada'
                          : 'Ada (${_size(size)})',
            ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context)),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
            ),
          ],
        ),
      );
}

class _Option extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  /// Menghapus data di HP ini.
  final bool destructive;

  const _Option({
    required this.icon,
    this.destructive = false,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: IconTile(
            icon: icon,
            color: destructive ? AppTheme.error(context) : AppTheme.accent(context),
            size: 42,
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: destructive ? AppTheme.error(context) : AppTheme.textPrimary(context),
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context)),
          ),
          onTap: onTap,
        ),
      );
}

/// Alasan mencadangkan, untuk yang belum masuk.
class _Invitation extends StatelessWidget {
  const _Invitation();

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sekarang datamu hanya ada di HP ini. Masuk dengan akun Google supaya transaksi, '
            'dompet, dan kuotamu dicadangkan otomatis.',
            style: TextStyle(fontSize: 14, height: 1.45, color: AppTheme.textPrimary(context)),
          ),
          const SizedBox(height: 16),
          AppCard(
            color: AppTheme.subtleBg(context),
            child: const Column(
              children: [
                _Benefit(Icons.phonelink_setup_rounded, 'Bisa dipulihkan saat ganti HP'),
                SizedBox(height: 12),
                _Benefit(Icons.lock_rounded, 'Tersimpan di folder khusus aplikasi di Google Drive-mu'),
                SizedBox(height: 12),
                _Benefit(Icons.wifi_off_rounded, 'Tetap bisa mencatat tanpa internet'),
              ],
            ),
          ),
        ],
      );
}

class _Benefit extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Benefit(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Row(
        children: [
          IconTile(icon: icon, color: AppTheme.accent(context), size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary(context),
              ),
            ),
          ),
        ],
      );
}
