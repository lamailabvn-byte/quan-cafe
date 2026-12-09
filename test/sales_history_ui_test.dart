import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/ui/sales_history_screen.dart';

void main() {
  testWidgets('bấm vào đơn trong lịch sử thấy chi tiết món, giá, tổng', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    final db = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() async {
      final an = await AuthService(db)
          .createStaff(name: 'An', pin: '1111', role: Role.owner);
      final cat = (await db.rootCategories()).first;
      final pid = await db.saveProduct(
        categoryId: cat.id,
        name: 'Bạc xỉu',
        price: 29000,
      );
      final p = await (db.select(
        db.products,
      )..where((t) => t.id.equals(pid))).getSingle();
      final o = await db.openOrderFor('Bàn 12', an.id);
      await db.setItemQuantity(o, p, 3);
      await db.payOrder(o, discount: 7000, paymentMethod: 'transfer');
    });
    await tester.pumpWidget(
      Provider<AppDatabase>.value(
        value: db,
        child: const MaterialApp(home: SalesHistoryScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    expect(find.textContaining('Bàn 12'), findsOneWidget);
    expect(find.text('3 Bạc xỉu'), findsOneWidget);
    await tester.tap(find.textContaining('Bàn 12'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Thành tiền'), findsOneWidget);
    expect(find.text('87.000'), findsOneWidget);
    expect(find.text('-7.000đ'), findsOneWidget);
    expect(find.text('80.000đ'), findsWidgets);
    expect(find.text('CK ngân hàng'), findsWidgets);
  });
}
