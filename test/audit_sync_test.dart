// Audit area: sync. Setiap tes menyatakan perilaku yang BENAR dan gagal pada
// kode saat ini karena cacat yang disebut di namanya.
//
// Memakai SQLite sungguhan (ffi) dan Google Drive palsu di tingkat HTTP, jadi
// seluruh jalur DriveSyncService asli ikut berjalan. hasInternetConnection()
// melakukan DNS lookup sungguhan: tes dilewati jika mesin ini offline.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tally/core/database/database_helper.dart';
import 'package:tally/core/services/drive_sync_service.dart';
import 'package:tally/core/services/google_auth_service.dart';
import 'package:tally/features/history/presentation/providers/history_providers.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:tally/shared/models/transaction_model.dart';
import 'package:tally/shared/models/wallet_model.dart';
import 'package:tally/shared/repositories/category_repository.dart';
import 'package:tally/shared/repositories/transaction_repository.dart';
import 'package:tally/shared/repositories/wallet_repository.dart';

class _RemoteFile {
  _RemoteFile(this.id, this.bytes, this.modified);
  final String id;
  List<int> bytes;
  DateTime modified;
}

/// Google Drive appDataFolder palsu (REST v3) untuk satu akun.
class FakeDrive extends http.BaseClient {
  final files = <_RemoteFile>[];
  DateTime clock = DateTime.utc(2026, 12, 25, 3);
  Duration step = const Duration(minutes: 1);
  int failLists = 0;
  int uploads = 0;
  int _nextId = 1;

  Future<void> Function()? onDownload;
  Future<void> Function()? onList;

  /// Dipanggil setelah potongan pertama isi file terkirim (jaringan lambat).
  Future<void> Function()? onUploadStarted;

  _RemoteFile store(List<int> bytes, {DateTime? modified}) {
    final f = _RemoteFile('f${_nextId++}', bytes, modified ?? _tick());
    files.add(f);
    return f;
  }

  DateTime _tick() => clock = clock.add(step);

  List<_RemoteFile> get _sorted =>
      [...files]..sort((a, b) => b.modified.compareTo(a.modified));

  List<int> get latest => _sorted.first.bytes;

  Map<String, Object?> _json(_RemoteFile f) => {
        'id': f.id,
        'name': 'tally_backup.db',
        'modifiedTime': f.modified.toIso8601String(),
        'size': '${f.bytes.length}',
      };

  http.StreamedResponse _reply(Object body, {int status = 200}) => http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Future<List<int>> _readMedia(http.BaseRequest request) async {
    final body = <int>[];
    var fired = false;
    await for (final chunk in request.finalize()) {
      body.addAll(chunk);
      if (!fired && body.length > 2000) {
        fired = true;
        await onUploadStarted?.call();
      }
    }
    final text = latin1.decode(body);
    const marker = 'Content-Transfer-Encoding: base64\r\n\r\n';
    final start = text.indexOf(marker) + marker.length;
    return base64.decode(text.substring(start, text.lastIndexOf('\r\n--')));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path.startsWith('/upload/')) {
      final media = await _readMedia(request);
      uploads++;
      if (request.method == 'POST') return _reply(_json(store(media)));
      final f = files.firstWhere((f) => path.endsWith('/${f.id}'));
      f
        ..bytes = media
        ..modified = _tick();
      return _reply(_json(f));
    }
    await request.finalize().drain<void>();
    if (request.method == 'DELETE') {
      files.removeWhere((f) => path.endsWith('/${f.id}'));
      return _reply({});
    }
    if (path.endsWith('/revisions')) return _reply({'revisions': []});
    if (path.endsWith('/files')) {
      if (failLists > 0) {
        failLists--;
        return _reply({
          'error': {'code': 503, 'message': 'Backend Error'},
        }, status: 503);
      }
      final res = _reply({'files': _sorted.map(_json).toList()});
      await onList?.call();
      return res;
    }
    final f = files.firstWhere((f) => path.endsWith('/${f.id}'));
    final bytes = [...f.bytes];
    await onDownload?.call();
    return http.StreamedResponse(
      Stream.value(bytes),
      200,
      contentLength: bytes.length,
      headers: {'content-type': 'application/octet-stream'},
    );
  }
}

class _FakeGoogle extends GoogleSignInPlatform {
  @override
  Future<void> init(InitParameters params) async {}
  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
          AttemptLightweightAuthenticationParameters params) =>
      null;
  @override
  bool supportsAuthenticate() => true;
  @override
  bool authorizationRequiresUserInteraction() => false;
  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async =>
      const AuthenticationResults(
        user: GoogleSignInUserData(email: 'a@example.com', id: '1', displayName: 'A'),
        authenticationTokens: AuthenticationTokenData(idToken: 'x'),
      );
  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
          ClientAuthorizationTokensForScopesParameters params) async =>
      const ClientAuthorizationTokenData(accessToken: 'token');
  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
          ServerAuthorizationTokensForScopesParameters params) async =>
      null;
  @override
  Future<void> signOut(SignOutParams params) async {}
  @override
  Future<void> disconnect(DisconnectParams params) async {}
}

/// Satu HP: folder database dan shared_preferences sendiri.
class Phone {
  Phone(this.dir);
  final Directory dir;
  Map<String, Object> prefs = {};
}

void main() {
  final sync = DriveSyncService.instance;
  final helper = DatabaseHelper.instance;
  final txRepo = TransactionRepository();
  final walletRepo = WalletRepository();
  final categoryRepo = CategoryRepository();

  late Directory root;
  late FakeDrive drive;
  Phone? active;
  var online = false;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    online = await sync.hasInternetConnection();
  });

  setUp(() {
    root = Directory.systemTemp.createTempSync('tally_sync_');
    drive = FakeDrive();
    active = null;
    sync.setCachedDriveClient(drive);
  });

  tearDown(() async {
    await helper.closeDatabase();
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Phone newPhone(String name) => Phone(Directory(p.join(root.path, name))..createSync());

  Future<void> use(Phone phone) async {
    final previous = active;
    if (previous != null) {
      final prefs = await SharedPreferences.getInstance();
      previous.prefs = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
    }
    await helper.closeDatabase();
    await databaseFactory.setDatabasesPath(phone.dir.path);
    // Sinkron latar belakang dari tes sebelumnya bisa membuka ulang database lama di sela itu
    await helper.closeDatabase();
    SharedPreferences.setMockInitialValues(phone.prefs);
    active = phone;
    await (await helper.database).execute('PRAGMA synchronous = OFF');
  }

  /// Login tersimpan agar sinkron latar belakang berjalan.
  Future<void> loggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('google_is_logged_in', true);
    await prefs.setString('google_user_email', 'a@example.com');
  }

  Future<void> markPending() async =>
      (await SharedPreferences.getInstance()).setBool('drive_has_pending_changes', true);

  Future<String> seedWallet() async =>
      (await walletRepo.getAll()).firstWhere((w) => w.name == 'Tunai').id;

  Future<void> addTx(String id, int amount, {String? wallet, String? category, bool pending = true}) async {
    final now = DateTime.now();
    await txRepo.insert(TransactionModel(
      id: id,
      type: TransactionType.expense,
      amount: amount,
      walletId: wallet ?? await seedWallet(),
      categoryId: category,
      occurredAt: now,
      localDate: '2026-12-25',
      createdAt: now,
      updatedAt: now,
    ));
    if (pending) await markPending();
  }

  Future<int> totalBalance() async =>
      (await walletRepo.getAll()).fold<int>(0, (sum, w) => sum + w.currentBalance);

  Future<void> addWallet(String id, String name, int opening) async {
    final now = DateTime.now();
    await walletRepo.insert(WalletModel(
      id: id,
      name: name,
      type: 'bank',
      openingBalance: opening,
      currentBalance: opening,
      isArchived: false,
      createdAt: now,
      updatedAt: now,
    ));
    await markPending();
  }

  Future<Set<String>> ids() async => {for (final t in await txRepo.getAll()) t.id};

  /// Id transaksi di dalam file cadangan cloud.
  Future<Set<String>> cloudIds([List<int>? bytes]) async {
    final file = File(p.join(root.path, 'inspect_${DateTime.now().microsecondsSinceEpoch}.db'));
    await file.writeAsBytes(bytes ?? drive.latest, flush: true);
    final db = await databaseFactory.openDatabase(file.path, options: OpenDatabaseOptions(readOnly: true));
    try {
      return {for (final r in await db.query('transactions', columns: ['id'])) r['id'] as String};
    } finally {
      await db.close();
    }
  }

  /// HP A dan B berisi data yang sama persis dan sudah tersinkron.
  Future<(Phone, Phone)> twoSyncedPhones({List<String> txs = const ['makan', 'bensin']}) async {
    final a = newPhone('a'), b = newPhone('b');
    await use(a);
    for (final id in txs) {
      await addTx(id, 50000);
    }
    expect(await sync.syncWithDrive(interactive: true), isTrue);
    await use(b);
    expect(await sync.syncWithDrive(interactive: true), isTrue);
    expect(await ids(), txs.toSet());
    return (a, b);
  }

  void syncTest(String name, Future<void> Function() body) => test(name, () async {
        if (!online) {
          markTestSkipped('butuh DNS (hasInternetConnection)');
          return;
        }
        await body();
      });

  group('penghapusan', () {
    syncTest('transaksi yang dihapus di HP A tidak muncul lagi setelah merge di HP A', () async {
      final (a, b) = await twoSyncedPhones();
      await use(b);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      await txRepo.delete('makan');
      await markPending();
      await sync.syncWithDrive(interactive: true);

      expect(await ids(), {'bensin', 'dari-b'});
    });

    syncTest('transaksi yang dihapus di HP A tidak dikembalikan oleh merge di HP B', () async {
      final (a, b) = await twoSyncedPhones();
      await use(a);
      await txRepo.delete('makan');
      await markPending();
      await sync.syncWithDrive(interactive: true);

      await use(b);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);
      await use(a);
      await sync.syncWithDrive(interactive: true);

      expect(await ids(), {'bensin', 'dari-b'});
    });

    syncTest('dompet yang dihapus (beserta transaksinya) tidak muncul lagi setelah merge', () async {
      final a = newPhone('a'), b = newPhone('b');
      await use(a);
      await addWallet('bca', 'BCA', 5000000);
      await addTx('belanja-bca', 100000, wallet: 'bca');
      await addTx('makan', 50000);
      await sync.syncWithDrive(interactive: true);
      await use(b);
      await sync.syncWithDrive(interactive: true);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      await walletRepo.delete('bca');
      await markPending();
      expect(await totalBalance(), -50000);
      await sync.syncWithDrive(interactive: true);

      expect(await totalBalance(), -60000);
    });

    syncTest('kategori yang dihapus tidak muncul lagi dalam keadaan kosong setelah merge', () async {
      final a = newPhone('a'), b = newPhone('b');
      await use(a);
      final food = (await categoryRepo.getAll()).firstWhere((c) => c.name == 'Makanan & Minuman').id;
      await addTx('makan', 50000, category: food);
      await sync.syncWithDrive(interactive: true);
      await use(b);
      await sync.syncWithDrive(interactive: true);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      await categoryRepo.delete(food);
      await markPending();
      await sync.syncWithDrive(interactive: true);

      expect(await categoryRepo.getById(food), isNull);
    });

    syncTest('menghapus transaksi terakhir tidak memulihkannya lagi dari cloud', () async {
      final a = newPhone('a');
      await use(a);
      await addTx('satu-satunya', 50000);
      await sync.syncWithDrive(interactive: true);

      await txRepo.delete('satu-satunya');
      await markPending();
      await sync.syncWithDrive(interactive: false);

      expect(await ids(), isEmpty);
    });
  });

  group('data lokal tertimpa', () {
    syncTest('dompet baru tidak hilang selama belum ada transaksi (pengguna baru)', () async {
      await use(newPhone('a'));
      await addWallet('bca', 'BCA', 5000000);
      await sync.syncWithDrive();
      await addWallet('dana', 'Dana', 1000000);
      await sync.syncWithDrive();

      expect((await walletRepo.getAll()).map((w) => w.id), containsAll(['bca', 'dana']));
      expect(await totalBalance(), 6000000);
    });

    syncTest('login Google tidak menghapus dompet yang sudah diisi sebelum transaksi pertama', () async {
      await use(newPhone('lama'));
      await addTx('cloud', 1000);
      await sync.syncWithDrive(interactive: true);

      await use(newPhone('baru'));
      await addWallet('bca', 'BCA', 5000000);
      GoogleSignInPlatform.instance = _FakeGoogle();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ok = await http.runWithClient(
        () => container.read(syncProvider.notifier).signIn(),
        () => drive,
      );
      final wallets = {for (final w in await walletRepo.getAll()) w.id};
      final txs = await ids();
      await GoogleAuthService.instance.signOut();

      expect(ok, isTrue);
      expect(txs, {'cloud'});
      expect(wallets, contains('bca'));
    });

    syncTest('sinkron tidak melaporkan berhasil jika satu-satunya dompet tidak diunggah', () async {
      await use(newPhone('a'));
      await walletRepo.delete(await seedWallet());
      await addWallet('bca', 'BCA', 5000000);
      final ok = await sync.syncWithDrive(interactive: true); // "Data berhasil disinkronkan"
      expect((berhasil: ok, fileDiCloud: drive.files.length), (berhasil: true, fileDiCloud: 1));
    });

    syncTest('data lokal tanpa tanda pending tidak diganti isi cloud pada sinkron pertama', () async {
      await use(newPhone('b'));
      await addTx('cloud', 1000);
      await sync.syncWithDrive(interactive: true);

      await use(newPhone('a'));
      await addTx('lokal', 75000, pending: false);
      await sync.syncWithDrive(interactive: true);

      expect(await ids(), containsAll(['lokal', 'cloud']));
    });

    syncTest('transaksi yang disimpan selama unduhan pemulihan tidak hilang', () async {
      final (a, b) = await twoSyncedPhones();
      await use(b);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      drive.onDownload = () => addTx('disimpan-saat-unduh', 99000);
      await sync.syncWithDrive();
      drive.onDownload = null;

      expect(await ids(), contains('disimpan-saat-unduh'));
    });

    syncTest('cadangan cloud yang rusak tidak menghancurkan database lokal', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      drive.store(utf8.encode('bukan database' * 500));
      try {
        await sync.restoreFromDrive();
      } catch (_) {}

      Set<String> after;
      try {
        after = await ids();
      } catch (e) {
        after = {'database lokal tidak bisa dibuka: $e'};
      }
      expect(after, {'makan'});
    });
  });

  group('cadangan cloud tertimpa', () {
    syncTest('tombol Cadangkan tidak membuang data yang lebih baru dari HP lain', () async {
      final (a, b) = await twoSyncedPhones();
      await use(b);
      await addTx('gaji-b', 5000000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(syncProvider.notifier).syncNow();
      expect(await cloudIds(), contains('gaji-b'));

      await use(b);
      await sync.syncWithDrive();
      expect(await ids(), contains('gaji-b'));
    });

    syncTest('gagal sesaat saat memeriksa cloud tidak dianggap "cloud kosong"', () async {
      final (a, b) = await twoSyncedPhones();
      await use(b);
      await addTx('gaji-b', 5000000);
      await sync.syncWithDrive(interactive: true);

      await use(a);
      drive.failLists = 1;
      await sync.syncWithDrive();
      expect(await cloudIds(), contains('gaji-b'));
    });

    syncTest('perubahan HP lain dalam 2 detik setelah unggahan sendiri tetap terbaca', () async {
      final (a, b) = await twoSyncedPhones();
      await use(b);
      await addTx('dari-b', 10000);
      await use(a);
      await addTx('dari-a', 20000);
      await sync.syncWithDrive(interactive: true);
      drive.files.single
        ..bytes = File(p.join(b.dir.path, 'tally.db')).readAsBytesSync()
        ..modified = drive.clock = drive.clock.add(const Duration(milliseconds: 1500));

      await addTx('dari-a-2', 30000);
      await sync.syncWithDrive();
      expect(await cloudIds(), containsAll(['dari-a', 'dari-a-2', 'dari-b']));
    });

    syncTest('ganti akun Google tidak menimpa cadangan akun kedua', () async {
      await use(newPhone('lain'));
      await addTx('milik-akun-2', 7000000);
      await sync.syncWithDrive(interactive: true);
      final akun2 = drive;

      final akun1 = FakeDrive()..clock = akun2.clock.add(const Duration(hours: 1));
      sync.setCachedDriveClient(akun1);
      await use(newPhone('a'));
      await addTx('milik-akun-1', 50000);
      await sync.syncWithDrive(interactive: true);

      await GoogleAuthService.instance.signOut();
      sync.setCachedDriveClient(akun2);
      await sync.syncWithDrive(interactive: true); // signIn() -> syncNow()
      await addTx('baru', 1000);
      await sync.syncWithDrive();

      expect(await cloudIds(akun2.latest), contains('milik-akun-2'));
    });

    syncTest('dua file cadangan pertama yang dibuat bersamaan digabung, bukan dibuang', () async {
      final a = newPhone('a'), b = newPhone('b');
      await use(a);
      await addTx('dari-a', 20000);
      await sync.syncWithDrive(interactive: true);
      final fileA = drive.files.single;
      drive.files.clear(); // B memeriksa cloud sebelum file A terlihat
      await use(b);
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);
      drive.files.add(fileA);

      await use(a);
      await sync.syncWithDrive(interactive: true);
      expect(await ids(), containsAll(['dari-a', 'dari-b']));
    });

    syncTest('satu transaksi yang disimpan saat unggahan berjalan tidak merusak file cadangan', () async {
      await use(newPhone('a'));
      final wallet = await seedWallet();
      final batch = (await helper.database).batch();
      for (var i = 0; i < 3000; i++) {
        final month = (i ~/ 280 + 1).toString().padLeft(2, '0');
        final day = '2026-$month-${(i ~/ 10 % 28 + 1).toString().padLeft(2, '0')}';
        batch.insert('transactions', {
          'id': 'tx-${i.toString().padLeft(6, '0')}-0000-0000-000000000000',
          'type': 'expense',
          'amount': 1000 + i,
          'wallet_id': wallet,
          'occurred_at': '${day}T10:00:00.000',
          'local_date': day,
          'created_at': '${day}T10:00:00.000',
          'updated_at': '${day}T10:00:00.000',
        });
      }
      await batch.commit(noResult: true);
      await markPending();

      drive.onUploadStarted = () async {
        drive.onUploadStarted = null;
        await addTx('kopi', 25000);
      };
      await sync.syncWithDrive();

      final file = File(p.join(root.path, 'torn.db'))..writeAsBytesSync(drive.latest);
      Object? result;
      try {
        final cloud = await databaseFactory.openDatabase(file.path, options: OpenDatabaseOptions(readOnly: true));
        result = (await cloud.rawQuery('PRAGMA integrity_check(1)')).first.values.first;
        await cloud.close();
      } catch (e) {
        result = e;
      }
      expect(result, 'ok');
    });
  });

  group('tanda pending', () {
    syncTest('perubahan selama unggahan tetap ditandai belum tersinkron', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      drive.onUploadStarted = () async {
        drive.onUploadStarted = null;
        await addTx('saat-unggah', 99000);
      };
      await sync.syncWithDrive();

      final inCloud = (await cloudIds()).contains('saat-unggah');
      expect(inCloud || await sync.hasPendingChanges(), isTrue,
          reason: 'tidak ada di cloud dan juga tidak ditandai pending');
    });

    syncTest('keluar akun menghapus status sinkron milik akun lama', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      await sync.syncWithDrive(interactive: true);
      await GoogleAuthService.instance.signOut();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.startsWith('drive_last')), isEmpty);
    });
  });

  group('merge', () {
    syncTest('menggabungkan dua HP tidak menggandakan kategori dan dompet bawaan', () async {
      await use(newPhone('b'));
      await addTx('dari-b', 10000);
      await sync.syncWithDrive(interactive: true);
      await use(newPhone('a'));
      await addTx('dari-a', 20000);
      await sync.syncWithDrive(interactive: true);

      expect(await ids(), {'dari-a', 'dari-b'});
      expect((
        dompet: (await walletRepo.getAll()).where((w) => w.name == 'Tunai').length,
        kategori: (await categoryRepo.getAll()).length,
      ), (dompet: 1, kategori: 13));
    });

    test('updated_at menyimpan zona waktu agar dua HP bisa dibandingkan', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      await txRepo.update((await txRepo.getById('makan'))!);
      final row = (await (await helper.database).query('transactions')).single;
      expect(DateTime.parse(row['updated_at'] as String).isUtc, isTrue, reason: '${row['updated_at']}');
    });

    test('kolom tambahan dari versi aplikasi lebih baru tidak menggagalkan merge', () async {
      final b = newPhone('b');
      await use(b);
      await addTx('dari-b', 10000);
      await (await helper.database).execute('ALTER TABLE transactions ADD COLUMN photo TEXT');
      await use(newPhone('a'));
      await addTx('dari-a', 20000);

      Object? error;
      try {
        await helper.importBackup(p.join(b.dir.path, 'tally.db'));
      } catch (e) {
        error = e;
      }
      expect(error, isNull);
      expect(await ids(), {'dari-a', 'dari-b'});
    });

    test('konversi kuota lama tidak mengalahkan editan HP lain yang lebih baru', () async {
      Map<String, Object?> budget(String period, int limit, String updated) => {
            'id': 'kos', 'name': 'Kos', 'daily_limit': limit, 'start_date': '2026-12-01',
            'end_date': null, 'period': period, 'is_active': 1,
            'created_at': '2026-12-01T08:00:00.000', 'updated_at': updated,
          };
      final b = newPhone('b');
      await use(b);
      await (await helper.database).insert('daily_budgets', budget('monthly', 1200000, '2026-12-20T10:00:00.000'));
      final a = newPhone('a');
      await use(a);
      await (await helper.database).insert('daily_budgets', budget('weekly', 280000, '2026-12-01T08:00:00.000'));
      await helper.closeDatabase(); // versi baru dibuka: weekly -> daily

      await helper.importBackup(p.join(b.dir.path, 'tally.db'));
      final row = (await (await helper.database).query('daily_budgets')).single;
      expect((row['period'], row['daily_limit']), ('monthly', 1200000));
    });
  });

  group('antarmuka', () {
    syncTest('pesan berhasil masih ada setelah syncNow selesai', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(syncProvider.notifier);
      await notifier.syncNow();
      expect(container.read(syncProvider).message, isNotNull);
    });

    syncTest('sinkron latar belakang yang gagal diberitahukan ke pengguna', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      await loggedIn();
      sync.invalidateCachedDriveApi(); // izin Drive dicabut / token kedaluwarsa

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final idle = sync.syncProgressStream.firstWhere((s) => s != SyncProgress.syncing);
      container.read(syncProvider);
      final result = await idle.timeout(const Duration(seconds: 60));
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(result == SyncProgress.error || container.read(syncProvider).error != null, isTrue,
          reason: 'hasil: $result, error: ${container.read(syncProvider).error}');
    });

    syncTest('sinkron berkala tanpa perubahan tidak memuat ulang Riwayat', () async {
      await use(newPhone('a'));
      await addTx('makan', 50000);
      await loggedIn();
      await sync.syncWithDrive(interactive: true);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final idle = sync.syncProgressStream.firstWhere((s) => s == SyncProgress.idle);
      container.read(syncProvider);
      await idle.timeout(const Duration(seconds: 60)); // sinkron pertama dari _init()

      var reloads = 0;
      container.listen(historyTransactionsProvider, (_, next) {
        if (next.isReloading) reloads++;
      });
      await container.read(historyTransactionsProvider.future);
      final before = container.read(transactionsVersionProvider);
      final done = sync.syncProgressStream.firstWhere((s) => s == SyncProgress.idle);
      sync.triggerBackgroundSync(immediate: true);
      await done.timeout(const Duration(seconds: 60));

      expect((container.read(transactionsVersionProvider) - before, reloads), (0, 0));
      await Future<void>.delayed(const Duration(milliseconds: 200)); // status lembar sinkron selesai dibaca
    });

    syncTest('layar bisa membaca database selama pemulihan berjalan', () async {
      await use(newPhone('a'));
      for (var i = 0; i < 20; i++) {
        await addTx('tx-$i', 1000);
      }
      await sync.syncWithDrive(interactive: true);

      final errors = <String>{};
      var running = true;
      Future<void> reader() async {
        while (running) {
          try {
            await txRepo.getAll();
          } catch (e) {
            errors.add('$e'.split('\n').first);
          }
          await Future<void>.delayed(Duration.zero);
        }
      }

      final readers = [for (var i = 0; i < 4; i++) reader()];
      for (var i = 0; i < 5; i++) {
        try {
          await sync.restoreFromDrive();
        } catch (e) {
          errors.add('restore: $e'.split('\n').first);
        }
      }
      running = false;
      await Future.wait(readers);
      expect(errors, isEmpty);
    });
  });
}
