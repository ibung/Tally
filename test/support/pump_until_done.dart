import 'package:flutter_test/flutter_test.dart';

/// Menjalankan [work] di zona asli sambil terus memompa. Operasi database milik aplikasi yang
/// masih berjalan di zona palsu memegang kunci database, jadi menunggu [work] dengan `runAsync`
/// saja bisa macet selamanya.
Future<T> pumpUntilDone<T>(WidgetTester t, Future<T> Function() work) async {
  Future<T>? result;
  var done = false;
  await t.runAsync(() async {
    result = work().whenComplete(() => done = true);
    result!.ignore();
  });
  // Batas waktu nyata, bukan jumlah putaran: di mesin lambat putarannya bisa habis duluan.
  final elapsed = Stopwatch()..start();
  while (!done && elapsed.elapsed < const Duration(seconds: 30)) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
    await t.pump(const Duration(milliseconds: 60));
  }
  if (!done) fail('operasi database tidak selesai');
  late T value;
  await t.runAsync(() async => value = await result!);
  return value;
}
