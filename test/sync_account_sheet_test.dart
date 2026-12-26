import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tally/core/services/drive_sync_service.dart';
import 'package:tally/core/theme/app_theme.dart';
import 'package:tally/features/sync/presentation/providers/sync_providers.dart';
import 'package:tally/features/sync/presentation/widgets/sync_account_sheet.dart';

class _FakeSync extends StateNotifier<SyncState> implements SyncNotifier {
  _FakeSync(super.state);

  final calls = <String>[];

  @override
  Future<bool> syncNow({bool acceptAccount = false}) async {
    calls.add(acceptAccount ? 'merge' : 'sync');
    return true;
  }

  @override
  Future<bool> restoreNow() async {
    calls.add('restore');
    return true;
  }

  @override
  Future<bool> signIn() async {
    calls.add('signIn');
    return true;
  }

  @override
  Future<void> signOut() async => calls.add('signOut');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _longEmail = 'nama.yang.sangat.panjang.sekali.untuk.sebuah.alamat.surel@contoh-perusahaan.co.id';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Future<_FakeSync> open(
    WidgetTester t,
    SyncState state, {
    bool loggedIn = true,
    bool online = true,
    double textScale = 1,
    bool dark = false,
    Size size = const Size(360, 640),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sync = _FakeSync(state);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        syncProvider.overrideWith((ref) => sync),
        isOnlineProvider.overrideWith((ref) => online),
        cachedGoogleUserProvider.overrideWith(
          (ref) async => loggedIn ? {'email': _longEmail, 'name': _longEmail, 'photo': null} : null,
        ),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              ref.watch(cachedGoogleUserProvider);
              return TextButton(
                onPressed: () => SyncAccountSheet.show(context),
                child: const Text('Buka'),
              );
            },
          ),
        ),
      ),
    ));
    await t.pump();
    await t.tap(find.text('Buka'));
    // Bukan pumpAndSettle: selama sinkron ada lingkaran yang terus berputar.
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    return sync;
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  final synced = SyncState(
    lastSyncTime: DateTime(2026, 11, 10, 19, 30),
    localTxCount: 1234,
    remoteBackup: const BackupInfo(exists: true, sizeBytes: 1536),
  );

  testWidgets('status menjawab apakah datanya sudah aman', (t) async {
    await open(t, synced);
    expect(find.text('Datamu aman'), findsOneWidget);
    expect(find.text('Ada (1,5 KB)'), findsOneWidget);

    await open(t, synced.copyWith(hasPending: true));
    expect(find.text('Ada yang belum dicadangkan'), findsOneWidget);
    expect(find.text('Datamu aman'), findsNothing);

    await open(t, const SyncState(localTxCount: 5));
    expect(find.text('Belum pernah dicadangkan'), findsOneWidget);

    await open(t, synced.copyWith(error: 'Google Drive penuh.'));
    expect(find.text('Pencadangan gagal'), findsOneWidget);
    expect(find.text('Google Drive penuh.'), findsOneWidget);

    await open(t, synced, online: false);
    expect(find.text('Lagi offline'), findsOneWidget);
  });

  testWidgets('pulihkan menyebut jumlah transaksi yang dihapus dan bisa dibatalkan', (t) async {
    final sync = await open(t, synced);
    await tap(t, find.text('Pulihkan dari cadangan'));
    expect(find.textContaining('1.234 transaksi di HP ini'), findsOneWidget);
    expect(find.textContaining('akan dihapus'), findsOneWidget);
    expect(find.textContaining('tidak bisa dikembalikan'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(sync.calls, isEmpty);

    await tap(t, find.text('Pulihkan dari cadangan'));
    await t.tap(find.text('Hapus dan ganti'));
    await t.pumpAndSettle();
    expect(sync.calls, ['restore']);
  });

  testWidgets('keluar mengingatkan perubahan yang belum dicadangkan', (t) async {
    final sync = await open(t, synced.copyWith(hasPending: true));
    await tap(t, find.text('Keluar dari akun Google'));
    expect(find.textContaining('Masih ada perubahan yang belum dicadangkan'), findsOneWidget);
    await t.tap(find.text('Ya, keluar'));
    await t.pumpAndSettle();
    expect(sync.calls, ['signOut']);
  });

  testWidgets('akun berbeda: hanya tiga pilihan, tanpa sinkron biasa', (t) async {
    final sync = await open(t, synced.copyWith(needsAccountChoice: true));
    expect(find.text('Sinkronkan sekarang'), findsNothing);
    expect(find.text('Pulihkan dari cadangan'), findsNothing);
    await tap(t, find.text('Gabungkan dengan akun ini'));
    expect(sync.calls, ['merge']);
    await tap(t, find.text('Pakai data dari akun ini saja'));
    expect(find.textContaining('1.234 transaksi di HP ini'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(sync.calls, ['merge']);
  });

  testWidgets('sesi berakhir dan belum masuk memakai tombol masuk', (t) async {
    var sync = await open(t, synced.copyWith(needsReconnect: true));
    await tap(t, find.text('Hubungkan ulang Google'));
    expect(sync.calls, ['signIn']);

    sync = await open(t, const SyncState(), loggedIn: false);
    await tap(t, find.text('Masuk dengan akun Google'));
    expect(sync.calls, ['signIn']);
  });

  testWidgets('selama sinkron semua tindakan terkunci', (t) async {
    final sync = await open(t, synced.copyWith(isSyncing: true), size: const Size(360, 1200));
    expect(find.text('Sedang menyinkronkan'), findsOneWidget);
    await t.tap(find.text('Pulihkan dari cadangan'), warnIfMissed: false);
    await t.tap(find.text('Keluar dari akun Google'), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(AlertDialog), findsNothing);
    expect(sync.calls, isEmpty);
  });

  testWidgets('email panjang dan teks besar muat di layar kecil, di semua keadaan', (t) async {
    final states = [
      synced,
      synced.copyWith(isSyncing: true),
      synced.copyWith(hasPending: true, error: 'Google Drive sedang bermasalah. Coba lagi nanti.'),
      synced.copyWith(
        needsAccountChoice: true,
        error: 'Data di HP ini milik $_longEmail, sedangkan kamu masuk sebagai $_longEmail.',
      ),
      synced.copyWith(needsReconnect: true),
    ];
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final dark in [false, true]) {
        for (final (i, state) in states.indexed) {
          await open(t, state, textScale: scale, dark: dark);
          expect(t.takeException(), isNull, reason: 'keadaan $i, skala $scale, gelap $dark');
        }
        await open(t, const SyncState(), loggedIn: false, textScale: scale, dark: dark);
        expect(t.takeException(), isNull, reason: 'belum masuk, skala $scale, gelap $dark');
      }
    }
  });
}
