import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/services/google_auth_service.dart';
import '../../../../core/services/drive_sync_service.dart';
import 'package:tally/shared/providers/ledger.dart';

class SyncState {
  final bool isSyncing;
  final bool isChecking;
  final DateTime? lastSyncTime;

  /// null berarti belum diketahui (belum diperiksa atau pemeriksaan gagal).
  final BackupInfo? remoteBackup;
  final int localTxCount;

  /// Ada perubahan di HP ini yang belum tersimpan di cloud.
  final bool hasPending;

  /// Data di HP ini milik akun Google lain: pengguna harus memilih digabung atau diganti.
  final bool needsAccountChoice;

  /// Sesi Google berakhir atau izin Drive belum diberikan.
  final bool needsReconnect;
  final String? message;
  final String? error;

  const SyncState({
    this.isSyncing = false,
    this.isChecking = false,
    this.lastSyncTime,
    this.remoteBackup,
    this.localTxCount = 0,
    this.hasPending = false,
    this.needsAccountChoice = false,
    this.needsReconnect = false,
    this.message,
    this.error,
  });

  /// [message] dan [error] bertahan sampai diganti atau dibersihkan dengan [clearNotice].
  SyncState copyWith({
    bool? isSyncing,
    bool? isChecking,
    DateTime? lastSyncTime,
    BackupInfo? remoteBackup,
    int? localTxCount,
    bool? hasPending,
    bool? needsAccountChoice,
    bool? needsReconnect,
    String? message,
    String? error,
    bool clearNotice = false,
  }) {
    return SyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      isChecking: isChecking ?? this.isChecking,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      remoteBackup: remoteBackup ?? this.remoteBackup,
      localTxCount: localTxCount ?? this.localTxCount,
      hasPending: hasPending ?? this.hasPending,
      needsAccountChoice: needsAccountChoice ?? this.needsAccountChoice,
      needsReconnect: needsReconnect ?? this.needsReconnect,
      message: message ?? (clearNotice ? null : this.message),
      error: error ?? (clearNotice ? null : this.error),
    );
  }
}

final googleUserProvider = StreamProvider<GoogleSignInAccount?>((ref) {
  return GoogleAuthService.instance.authStateChanges;
});

final cachedGoogleUserProvider = FutureProvider<Map<String, String?>?>((ref) async {
  return GoogleAuthService.instance.getCachedUserData();
});

/// Diperbarui setiap kali sinkron atau pemeriksaan cadangan berjalan, tanpa polling.
final isOnlineProvider = StateProvider<bool>((ref) => true);

class SyncNotifier extends StateNotifier<SyncState> {
  final Ref ref;
  StreamSubscription<SyncProgress>? _progressSub;
  StreamSubscription<void>? _dataSub;

  DriveSyncService get _service => DriveSyncService.instance;

  SyncNotifier(this.ref) : super(const SyncState()) {
    _progressSub = _service.syncProgressStream.listen(_onBackgroundProgress);
    _dataSub = _service.dataUpdatedStream.listen((_) {
      if (mounted) reloadLedger(ref);
    });
    _init();
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    _dataSub?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    await _refreshStatus();
    if (mounted) _service.triggerBackgroundSync(immediate: true);
  }

  void _onBackgroundProgress(SyncProgress progress) {
    if (!mounted) return;
    switch (progress) {
      case SyncProgress.syncing:
        state = state.copyWith(isSyncing: true);
      case SyncProgress.success:
        // Pesan gagal yang lama sudah tidak berlaku.
        if (state.error != null) state = state.copyWith(clearNotice: true);
        _onSynced();
      case SyncProgress.error:
        _onFailed(_service.lastError ?? const SyncException(SyncFailure.other, 'Sinkronisasi gagal.'));
      case SyncProgress.idle:
        if (state.isSyncing) state = state.copyWith(isSyncing: false);
    }
  }

  /// Memuat ulang angka yang ditampilkan di lembar sinkron dari database lokal. Hanya
  /// keterangan, jadi jika gagal dibaca angka terakhir tetap ditampilkan.
  Future<void> _refreshStatus() async {
    try {
      final lastTime = await _service.getLastSyncTime();
      final txCount = await DatabaseHelper.instance.getTransactionCount();
      final pending = await _service.hasPendingChanges();
      if (!mounted) return;
      state = state.copyWith(lastSyncTime: lastTime, localTxCount: txCount, hasPending: pending);
    } catch (e) {
      debugPrint('Status sinkron gagal dibaca: $e');
    }
  }

  void _onSynced() {
    ref.read(isOnlineProvider.notifier).state = true;
    state = state.copyWith(isSyncing: false, needsAccountChoice: false, needsReconnect: false);
    unawaited(_refreshStatus());
  }

  void _onFailed(SyncException e, {bool byUser = false}) {
    ref.read(isOnlineProvider.notifier).state = e.kind != SyncFailure.offline;
    // Offline di latar belakang hal biasa, sudah terlihat dari status online.
    final show = byUser || e.kind != SyncFailure.offline;
    state = state.copyWith(
      isSyncing: false,
      clearNotice: show,
      error: show ? e.message : null,
      needsAccountChoice: e.kind == SyncFailure.accountChanged,
      needsReconnect: e.kind == SyncFailure.signedOut,
    );
    unawaited(_refreshStatus());
  }

  /// Menjalankan [action] dari tombol pengguna dan mengubah hasilnya menjadi pesan.
  Future<bool> _run(String progress, Future<void> Function() action, String Function(int txCount) done) async {
    state = state.copyWith(isSyncing: true, clearNotice: true, message: progress);
    try {
      await action();
      final txCount = await DatabaseHelper.instance.getTransactionCount();
      if (!mounted) return true;
      state = state.copyWith(clearNotice: true, message: done(txCount));
      _onSynced();
      await checkRemoteBackup();
      return true;
    } catch (e) {
      if (mounted) _onFailed(SyncException.from(e), byUser: true);
      return false;
    }
  }

  Future<void> checkRemoteBackup() async {
    state = state.copyWith(isChecking: true);
    try {
      final info = await _service.checkRemoteBackup();
      if (!mounted) return;
      ref.read(isOnlineProvider.notifier).state = true;
      state = state.copyWith(isChecking: false, remoteBackup: info);
    } on SyncException catch (e) {
      if (!mounted) return;
      ref.read(isOnlineProvider.notifier).state = e.kind != SyncFailure.offline;
      state = state.copyWith(isChecking: false, needsReconnect: e.kind == SyncFailure.signedOut);
    }
    await _refreshStatus();
  }

  Future<bool> signIn() async {
    state = state.copyWith(isSyncing: true, clearNotice: true, message: 'Menghubungkan akun Google...');
    try {
      final user = await GoogleAuthService.instance.signIn();
      ref.invalidate(cachedGoogleUserProvider);
      if (user == null) throw const SyncException(SyncFailure.other, 'Login dibatalkan.');
    } catch (e) {
      if (!mounted) return false;
      final canceled = e is GoogleSignInException && e.code == GoogleSignInExceptionCode.canceled;
      _onFailed(
        canceled ? const SyncException(SyncFailure.other, 'Login dibatalkan.') : SyncException.from(e),
        byUser: true,
      );
      return false;
    }
    if (!mounted) return true;
    await syncNow();
    return true;
  }

  Future<void> signOut() async {
    await GoogleAuthService.instance.signOut();
    ref.invalidate(cachedGoogleUserProvider);
    final txCount = await DatabaseHelper.instance.getTransactionCount();
    if (mounted) state = SyncState(localTxCount: txCount);
  }

  /// [acceptAccount] menggabungkan data HP ini dengan akun Google yang berbeda.
  Future<bool> syncNow({bool acceptAccount = false}) => _run(
        'Menyinkronkan dengan Google Drive...',
        () => _service.syncWithDrive(interactive: true, acceptAccount: acceptAccount),
        (n) => 'Sinkron selesai. $n transaksi tersimpan di HP ini dan Google Drive.',
      );

  Future<bool> restoreNow() => _run(
        'Mengunduh cadangan dari Google Drive...',
        _service.restoreFromDrive,
        (n) => 'Cadangan dipulihkan. $n transaksi dimuat.',
      );
}

final syncProvider = StateNotifierProvider<SyncNotifier, SyncState>((ref) {
  return SyncNotifier(ref);
});
