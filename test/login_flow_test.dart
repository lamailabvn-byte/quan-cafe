import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/login_screen.dart';

void main() {
  testWidgets(
    'chọn người, bấm PIN trên bàn phím số là vào; mở lại app vẫn đăng nhập',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 860));
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      await tester.runAsync(
        () =>
            auth.createStaff(name: 'Nguyễn Lâm', pin: '1234', role: Role.owner),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppDatabase>.value(value: db),
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => SyncService(db)),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      await settle();
      await tester.tap(find.text('Nguyễn Lâm'));
      await settle();
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.text(d));
        await settle();
      }
      expect(auth.isLoggedIn, isTrue);

      // Mở lại app: phiên cũ được nhớ.
      final again = AuthService(db);
      await tester.runAsync(again.restore);
      expect(again.current?.name, 'Nguyễn Lâm');
      again.logout();
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 50)),
      );
      final third = AuthService(db);
      await tester.runAsync(third.restore);
      expect(third.isLoggedIn, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
