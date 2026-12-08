import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/main.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/account_screen.dart';
import 'package:quan_cafe/ui/login_screen.dart';
import 'package:quan_cafe/ui/setup_owner_screen.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
}

Widget app(AppDatabase db, AuthService auth, SyncService sync) => MultiProvider(
  providers: [
    Provider<AppDatabase>.value(value: db),
    ChangeNotifierProvider.value(value: auth),
    ChangeNotifierProvider.value(value: sync),
  ],
  child: const MaterialApp(home: RootGate()),
);

void main() {
  testWidgets('máy mới: chỉ có Đăng nhập tài khoản quán, không có Đăng ký', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final db = AppDatabase(NativeDatabase.memory());
    final sync = SyncService(db);
    await tester.pumpWidget(app(db, AuthService(db), sync));
    await settle(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(find.text('Đăng ký mới'), findsNothing);
    expect(find.textContaining('Dùng thử'), findsNothing);
    expect(find.text('Đăng nhập tài khoản quán'), findsOneWidget);

    // Bấm đăng nhập khi chưa nhập gì -> báo lỗi tại chỗ, không gọi mạng.
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pump();
    expect(find.text('Email không hợp lệ'), findsOneWidget);
  });

  testWidgets('đã có chủ quán trên máy: vào thẳng màn hình nhập PIN', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    await tester.runAsync(
      () => auth.createStaff(name: 'Lâm', pin: '1234', role: Role.owner),
    );
    await tester.pumpWidget(app(db, auth, SyncService(db)));
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
