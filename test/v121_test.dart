import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/ui/cash_book_screen.dart';

void main() {
  test(
    'mật khẩu mặc định 123456 phải đổi, đổi xong đăng nhập bằng mật khẩu mới',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      await auth.createStaff(
        name: 'Hoa',
        pin: '5678',
        role: Role.staff,
        username: 'hoa',
        password: '123456',
      );
      expect(await auth.loginWithPassword('hoa', '123456'), isTrue);
      expect(auth.mustChangePassword, isTrue);
      expect(
        await auth.changePassword('sai', 'moi12345'),
        'Mật khẩu cũ không đúng',
      );
      expect(await auth.changePassword('123456', '123456'), isNotNull);
      expect(await auth.changePassword('123456', 'moi12345'), isNull);
      expect(auth.mustChangePassword, isFalse);
      auth.logout();
      expect(await auth.loginWithPassword('hoa', '123456'), isFalse);
      expect(await auth.loginWithPassword('hoa', 'moi12345'), isTrue);
      await db.close();
    },
  );

  test('giờ phát sinh cộng vào giờ công, xóa được', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    final nv = await auth.createStaff(
      name: 'Hoa',
      pin: '5678',
      role: Role.staff,
    );
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day, 1);
    expect(
      await db.addExtraAttendance(
        nv.id,
        from: from,
        to: from,
        reason: 'x',
        editorName: 'Chủ',
      ),
      isNotNull,
    );
    expect(
      await db.addExtraAttendance(
        nv.id,
        from: from,
        to: from.add(const Duration(minutes: 90)),
        reason: 'Dọn kho',
        editorName: 'Chủ',
      ),
      isNull,
    );
    final m0 = DateTime(now.year, now.month);
    final m1 = DateTime(now.year, now.month + 1);
    var h = (await db.staffHours(m0, m1)).single;
    expect(h.hours, closeTo(1.5, 0.01));
    final a = (await db.watchAttendance(m0, m1).first).single.$1;
    expect(AppDatabase.isExtraAttendance(a), isTrue);
    await db.deleteExtraAttendance(a.id);
    expect(await db.watchAttendance(m0, m1).first, isEmpty);
    await db.close();
  });

  testWidgets('nhân viên chỉ thấy khoản thu chi mình nhập, không thấy lời lỗ', (
    t,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    late StaffData chu, nv;
    await t.runAsync(() async {
      chu = await auth.createStaff(name: 'Chủ', pin: '1234', role: Role.owner);
      nv = await auth.createStaff(name: 'Hoa', pin: '5678', role: Role.staff);
      await db.addExpense(
        kind: 'chi',
        category: 'Đá',
        amount: 30000,
        staffId: chu.id,
      );
      await db.addExpense(
        kind: 'chi',
        category: 'Sữa',
        amount: 40000,
        staffId: nv.id,
      );
      await auth.login(nv.id, '5678');
    });
    await t.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider<AuthService?>.value(value: auth),
        ],
        child: const MaterialApp(home: CashBookScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
      t.takeException();
    }
    expect(find.text('Lời / lỗ'), findsNothing);
    expect(find.text('Excel'), findsNothing);
    expect(find.text('Sữa'), findsOneWidget);
    expect(find.text('Đá'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
