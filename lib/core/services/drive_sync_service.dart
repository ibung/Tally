import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';
import '../database/database_merge.dart';
import 'google_auth_service.dart';

class BackupInfo {
  final bool exists;
  final DateTime? modifiedTime;
  final int? sizeBytes;
  final String? fileId;

  const BackupInfo({
    required this.exists,
    this.modifiedTime,
    this.sizeBytes,
    this.fileId,
  });
}

enum SyncProgress { idle, syncing, success, error }

enum SyncFailure {
  offline,

  /// Belum login, sesi berakhir, atau izin Drive belum diberikan.
  signedOut,

  /// Akun Google berbeda dari yang terakhir dipakai data di HP ini.
  accountChanged,
  other,
}

/// Kegagalan sinkron dengan pesan yang siap ditampilkan ke pengguna.
class SyncException implements Exception {
  const SyncException(this.kind, this.message);
  final SyncFailure kind;
  final String message;

  static const offline = SyncException(
    SyncFailure.offline,
    'Tidak ada koneksi internet. Data kamu aman di HP ini dan dicadangkan otomatis saat online.',
  );

  factory SyncException.from(Object error) => switch (error) {
        final SyncException e => e,
        SocketException() || TimeoutException() || HandshakeException() || http.ClientException() => offline,
        drive.DetailedApiRequestError(status: 401) => signedOut,
        drive.DetailedApiRequestError(status: 403, message: final m) => SyncException(
            SyncFailure.other,
            'Google Drive menolak permintaan${m == null ? '' : ': $m'}',
          ),
        drive.DetailedApiRequestError(:final status) => SyncException(
            SyncFailure.other,
            'Google Drive sedang bermasalah (kode $status). Coba lagi nanti.',
          ),
        FileSystemException() => const SyncException(
            SyncFailure.other,
            'Penyimpanan HP penuh atau tidak bisa ditulis.',
          ),
        _ => const SyncException(SyncFailure.other, 'Sinkronisasi gagal. Data di HP ini tetap aman, coba lagi nanti.'),
      };

  static const signedOut = SyncException(
    SyncFailure.signedOut,
    'Sesi Google berakhir atau izin Google Drive belum diberikan. Hubungkan ulang akun kamu.',
  );

  @override
  String toString() => message;
}

/// Sinkron dua arah dengan satu file cadangan di folder tersembunyi Google Drive.
///
/// Aturannya: isi cloud selalu digabung ke database lokal, tidak pernah menimpanya, lalu hasil
/// gabungan diunggah jika cloud ketinggalan. Karena tiap HP menyimpan datanya sendiri dan
/// mengulang penggabungan saat cloud berubah, unggahan yang bertabrakan akan pulih sendiri.
class DriveSyncService {
  DriveSyncService._();
  static final DriveSyncService instance = DriveSyncService._();

  static const _backupFileName = 'tally_backup.db';

  // Kunci status di tabel sync_state.
  static const _stateRemote = 'remote_signature';
  static const _stateSyncedSeq = 'synced_seq';
  static const _stateLastSync = 'last_sync_ms';
  static const _stateAccount = 'account';

  final _progress = StreamController<SyncProgress>.broadcast();
  Stream<SyncProgress> get syncProgressStream => _progress.stream;
  SyncProgress _currentProgress = SyncProgress.idle;
  SyncProgress get currentProgress => _currentProgress;

  final _dataUpdatedController = StreamController<void>.broadcast();

  /// Hanya terpicu jika isi database lokal benar-benar berubah karena sinkron.
  Stream<void> get dataUpdatedStream => _dataUpdatedController.stream;

  /// Kegagalan terakhir, null jika sinkron terakhir berhasil.
  SyncException? get lastError => _lastError;
  SyncException? _lastError;

  Timer? _debounceTimer;
  Timer? _periodicTimer;
  bool _backgroundQueued = false;

  /// Ekor antrean: sinkron manual dan otomatis tidak pernah berjalan bersamaan.
  Future<void> _tail = Future.value();

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Cek perubahan dari HP lain tiap 3 menit, hanya selama aplikasi tampil di layar.
  void startPeriodicSync() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(
      const Duration(minutes: 3),
      (_) => triggerBackgroundSync(immediate: true),
    );
  }

  void stopPeriodicSync() => _periodicTimer?.cancel();

  /// Cek koneksi internet sederhana via DNS lookup ke google.com
  Future<bool> hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 4));
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Ada perubahan data lokal yang belum tersimpan di cloud.
  Future<bool> hasPendingChanges() async {
    final state = await DatabaseHelper.instance.readSyncState();
    final synced = int.tryParse(state[_stateSyncedSeq] ?? '') ?? 0;
    return await DatabaseHelper.instance.getChangeSeq() != synced;
  }

  Future<DateTime?> getLastSyncTime() async {
    final ms = int.tryParse((await DatabaseHelper.instance.readSyncState())[_stateLastSync] ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Melupakan status cloud akun ini saat keluar. Nama akunnya tetap diingat supaya data akun
  /// ini tidak tercampur diam-diam jika kemudian masuk dengan akun lain.
  Future<void> forgetRemote() async {
    invalidateCachedDriveApi();
    _lastError = null;
    await DatabaseHelper.instance.writeSyncState({
      _stateRemote: null,
      _stateSyncedSeq: null,
      _stateLastSync: null,
    });
  }

  drive.DriveApi? _cachedDriveApi;
  DateTime? _cachedDriveApiTime;

  void setCachedDriveClient(http.Client client) {
    _cachedDriveApi = drive.DriveApi(client);
    _cachedDriveApiTime = DateTime.now();
  }

  void invalidateCachedDriveApi() {
    _cachedDriveApi = null;
    _cachedDriveApiTime = null;
  }

  Future<drive.DriveApi> _getDriveApi({required bool interactive}) async {
    final cached = _cachedDriveApi;
    if (cached != null && DateTime.now().difference(_cachedDriveApiTime!).inMinutes < 45) return cached;

    final client = await GoogleAuthService.instance.getDriveAuthClient(interactive: interactive);
    if (client == null) throw SyncException.signedOut;
    setCachedDriveClient(client);
    return _cachedDriveApi!;
  }

  /// Menjalankan [action], mengulang sekali dengan token baru jika token lama sudah ditolak.
  Future<T> _withDrive<T>(bool interactive, Future<T> Function(drive.DriveApi api) action) async {
    try {
      if (!await hasInternetConnection()) throw SyncException.offline;
      try {
        return await action(await _getDriveApi(interactive: interactive));
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status != 401) rethrow;
        invalidateCachedDriveApi();
        await GoogleAuthService.instance.discardAccessToken();
        return await action(await _getDriveApi(interactive: interactive));
      }
    } catch (e) {
      if (e is! SyncException) debugPrint('Sinkron gagal: $e');
      throw SyncException.from(e);
    }
  }

  /// Semua file cadangan di appDataFolder, terbaru lebih dulu.
  Future<List<drive.File>> _listBackups(drive.DriveApi api) async {
    final result = await api.files
        .list(
          spaces: 'appDataFolder',
          q: "name = '$_backupFileName' and trashed = false",
          orderBy: 'modifiedTime desc',
          $fields: 'files(id, name, modifiedTime, size)',
        )
        .timeout(const Duration(seconds: 30));
    return result.files ?? const [];
  }

  static String _signature(List<drive.File> files) =>
      (files.map((f) => '${f.id}@${f.modifiedTime?.millisecondsSinceEpoch}').toList()..sort()).join(',');

  /// Info cadangan di cloud. Melempar [SyncException] jika tidak bisa diperiksa: gagal
  /// memeriksa tidak sama dengan "tidak ada cadangan".
  Future<BackupInfo> checkRemoteBackup({bool interactive = false}) {
    return _withDrive(interactive, (api) async {
      final files = await _listBackups(api);
      if (files.isEmpty) return const BackupInfo(exists: false);
      final file = files.first;
      return BackupInfo(
        exists: true,
        fileId: file.id,
        modifiedTime: file.modifiedTime,
        sizeBytes: int.tryParse(file.size ?? ''),
      );
    });
  }

  /// Mengunduh [file] ke file sementara lalu memasukkannya ke database lokal.
  Future<MergeResult> _import(drive.DriveApi api, drive.File file, {required bool replace}) async {
    final media = await api.files.get(file.id!, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final bytes = await media.stream
        .fold(BytesBuilder(copy: false), (builder, chunk) => builder..add(chunk))
        .timeout(const Duration(minutes: 3));
    final expected = int.tryParse(file.size ?? '');
    if (expected != null && expected != bytes.length) {
      throw const SocketException('Unduhan cadangan terputus');
    }

    final path = join(dirname(await DatabaseHelper.instance.getDatabaseFilePath()), 'tally_download.db');
    try {
      await File(path).writeAsBytes(bytes.takeBytes(), flush: true);
      return await DatabaseHelper.instance.importBackup(path, replace: replace);
    } finally {
      try {
        await deleteDatabase(path);
      } catch (_) {
        // Hanya file sementara: akan ditimpa pada unduhan berikutnya.
      }
    }
  }

  /// Data milik akun lama tidak boleh tercampur ke cloud akun lain tanpa persetujuan.
  Future<void> _claimAccount({required bool accept}) async {
    final email = (await GoogleAuthService.instance.getCachedUserData())?['email'];
    final known = (await DatabaseHelper.instance.readSyncState())[_stateAccount];
    if (email == null || email == known) return;
    if (known != null && !accept && !await DatabaseHelper.instance.isPristine()) {
      throw SyncException(
        SyncFailure.accountChanged,
        'Data di HP ini milik $known, sedangkan kamu masuk sebagai $email.',
      );
    }
    await DatabaseHelper.instance.writeSyncState({
      _stateAccount: email,
      _stateRemote: null,
      _stateSyncedSeq: null,
    });
  }

  /// Menggabungkan cloud dan HP ini, lalu mengunggah hasilnya jika cloud ketinggalan.
  ///
  /// Jika [interactive] false (latar belakang), kegagalan mengembalikan false dan tersimpan di
  /// [lastError]. [acceptAccount] menyetujui penggabungan dengan akun Google yang berbeda.
  Future<bool> syncWithDrive({bool interactive = false, bool acceptAccount = false}) {
    return _exclusive(() async {
      try {
        await _withDrive(interactive, (api) => _sync(api, acceptAccount: acceptAccount));
        _lastError = null;
        return true;
      } on SyncException catch (e) {
        _lastError = e;
        if (interactive) rethrow;
        return false;
      }
    });
  }

  Future<void> _sync(drive.DriveApi api, {required bool acceptAccount}) async {
    final db = DatabaseHelper.instance;
    await _claimAccount(accept: acceptAccount);

    for (var attempt = 0; attempt < 4; attempt++) {
      final files = await _listBackups(api);
      final signature = _signature(files);
      final bool cloudBehind;
      if (files.isEmpty) {
        cloudBehind = !await db.isPristine();
      } else if (signature == (await db.readSyncState())[_stateRemote]) {
        cloudBehind = await hasPendingChanges();
      } else {
        cloudBehind = await _mergeAll(api, files);
      }

      if (cloudBehind) {
        final copy = await db.snapshot();
        // HP lain mengunggah sejak pemeriksaan tadi: gabungkan dulu.
        if (_signature(await _listBackups(api)) != signature) continue;
        final uploaded = await _upload(api, copy.bytes, files);
        await db.writeSyncState({
          _stateRemote: _signature([uploaded]),
          _stateSyncedSeq: '${copy.changeSeq}',
        });
      }
      await db.writeSyncState({_stateLastSync: '${DateTime.now().millisecondsSinceEpoch}'});
      return;
    }
    throw const SyncException(SyncFailure.other, 'HP lain sedang menyinkronkan. Coba lagi sebentar.');
  }

  /// Menggabungkan semua file cadangan. True jika cloud perlu diunggah ulang.
  Future<bool> _mergeAll(drive.DriveApi api, List<drive.File> files) async {
    final db = DatabaseHelper.instance;
    var behind = files.length > 1;
    MergeResult? last;
    for (final file in files.reversed) {
      try {
        last = await _import(api, file, replace: false);
        behind = behind || last.remoteBehind;
        if (last.localChanged) _dataUpdatedController.add(null);
      } on BackupUnreadableException {
        // Cadangan rusak hanya boleh diganti jika HP ini punya data untuk menggantikannya.
        if (await db.isPristine()) {
          throw const SyncException(SyncFailure.other, 'File cadangan di Google Drive rusak dan tidak bisa dibaca.');
        }
        behind = true;
      }
    }
    await db.writeSyncState({
      _stateRemote: _signature(files),
      if (!behind) _stateSyncedSeq: '${last!.changeSeq}',
    });
    return behind;
  }

  Future<drive.File> _upload(drive.DriveApi api, List<int> bytes, List<drive.File> existing) async {
    const fields = 'id, name, modifiedTime';
    final media = drive.Media(Stream.value(bytes), bytes.length);
    // Batas unggah sekali kirim di Drive adalah 5 MB.
    final options = bytes.length > 4 * 1024 * 1024 ? drive.ResumableUploadOptions() : drive.UploadOptions.defaultOptions;
    final request = existing.isEmpty
        ? api.files.create(
            drive.File()
              ..name = _backupFileName
              ..parents = ['appDataFolder'],
            uploadMedia: media,
            uploadOptions: options,
            $fields: fields,
          )
        : api.files.update(
            drive.File(),
            existing.first.id!,
            uploadMedia: media,
            uploadOptions: options,
            $fields: fields,
          );
    final uploaded = await request.timeout(const Duration(minutes: 5));

    // Isi file lain sudah ikut digabung, jadi aman dihapus.
    for (final file in existing.skip(1)) {
      try {
        await api.files.delete(file.id!);
      } catch (_) {}
    }
    return uploaded;
  }

  /// Membuang data di HP ini dan menggantinya dengan cadangan terbaru di cloud.
  Future<void> restoreFromDrive({bool interactive = true}) {
    return _exclusive(() async {
      try {
        await _withDrive(interactive, (api) async {
          final files = await _listBackups(api);
          if (files.isEmpty) {
            throw const SyncException(SyncFailure.other, 'Belum ada cadangan di Google Drive.');
          }
          final MergeResult result;
          try {
            result = await _import(api, files.first, replace: true);
          } on BackupUnreadableException {
            throw const SyncException(
              SyncFailure.other,
              'File cadangan di Google Drive rusak. Data di HP ini tidak diubah.',
            );
          }
          final single = files.length == 1;
          await DatabaseHelper.instance.writeSyncState({
            _stateAccount: (await GoogleAuthService.instance.getCachedUserData())?['email'],
            _stateRemote: single ? _signature(files) : null,
            _stateSyncedSeq: single ? '${result.changeSeq}' : null,
            _stateLastSync: '${DateTime.now().millisecondsSinceEpoch}',
          });
          _dataUpdatedController.add(null);
        });
        _lastError = null;
      } on SyncException catch (e) {
        _lastError = e;
        rethrow;
      }
    });
  }

  /// Sinkron otomatis di latar belakang. Tanpa [immediate], perubahan beruntun digabung
  /// menjadi satu sinkron setelah 2,5 detik.
  void triggerBackgroundSync({bool immediate = false}) {
    _debounceTimer?.cancel();
    if (immediate) {
      unawaited(_runBackgroundSync());
    } else {
      _debounceTimer = Timer(const Duration(milliseconds: 2500), () => unawaited(_runBackgroundSync()));
    }
  }

  Future<void> _runBackgroundSync() async {
    // Satu antrean cukup: sinkron yang menunggu akan membawa semua perubahan sampai saat itu.
    if (_backgroundQueued) return;
    _backgroundQueued = true;
    try {
      await _exclusive(() async => _backgroundQueued = false);
      if (!await GoogleAuthService.instance.isLoggedIn()) return;
      _emit(SyncProgress.syncing);
      final success = await syncWithDrive();
      _emit(success ? SyncProgress.success : SyncProgress.error);
      _emit(SyncProgress.idle);
    } catch (_) {
      _backgroundQueued = false;
      _emit(SyncProgress.idle);
    }
  }

  void _emit(SyncProgress progress) {
    _currentProgress = progress;
    _progress.add(progress);
  }
}
