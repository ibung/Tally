import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tally/app.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID', null));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tombol kembali: tab lain ke Beranda, dari Beranda keluar aplikasi', (t) async {
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    // WidgetsApp hanya melapor ke Android setelah aplikasi aktif.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    int tab() => t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
    int exits() => calls.where((c) => c.method == 'SystemNavigator.pop').length;
    Object? handlesBack() =>
        calls.lastWhere((c) => c.method == 'SystemNavigator.setFrameworkHandlesBack').arguments;
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    await t.pumpWidget(const ProviderScope(child: TallyApp()));
    await t.pump(const Duration(milliseconds: 1100));
    await settle();

    for (final (i, label) in ['Riwayat', 'Dompet', 'Kuota', 'Kategori'].indexed) {
      await t.tap(find.text(label).hitTestable().last);
      await settle();
      expect(tab(), i + 1);
      expect(handlesBack(), isTrue, reason: 'Android akan menutup aplikasi dari tab $label');
      await t.binding.handlePopRoute();
      await settle();
      expect(tab(), 0);
      expect(exits(), 0);
    }

    await t.binding.handlePopRoute();
    await settle();
    expect(exits(), 1);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}
