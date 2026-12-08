import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/home_screen.dart';
import 'package:quan_cafe/ui/tables_screen.dart';

/// Nhân viên ngoài ca không vào được Bán hàng; vào ca rồi thì vào được.
void main() {
  testWidgets('nhân viên phải vào ca mới bán hàng được', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    late StaffData an;
    await tester.runAsync(() async {
      await auth.createStaff(name: 'Lâm', pin: '9999', role: Role.admin);
      an = await auth.createStaff(name: 'An', pin: '1111', role: Role.staff);
      await auth.login(an.id, '1111');
    });
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => SyncService(db)),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await settle();
    await tester.tap(find.text('Bán hàng'));
    await settle();
    expect(find.text('Chưa vào ca'), findsOneWidget);
    expect(find.byType(TablesScreen), findsNothing);
    await tester.tap(find.text('Đóng'));
    await settle();

    await tester.runAsync(() => db.checkIn(an.id));
    await tester.tap(find.text('Bán hàng'));
    await settle();
    expect(find.byType(TablesScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
