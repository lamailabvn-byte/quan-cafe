import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/ui/order_actions.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  test('sửa giá từng món, nhật ký ghi ai làm gì', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    final chu = await auth.createStaff(
      name: 'Chủ',
      pin: '1234',
      role: Role.owner,
    );
    final nv = await auth.createStaff(
      name: 'Hoa',
      pin: '5678',
      role: Role.staff,
    );
    expect(await auth.login(chu.id, '1234'), isTrue);
    expect(db.actorId, chu.id);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Cà phê sữa',
      price: 25000,
    );
    await db.saveProduct(
      id: pid,
      categoryId: cat.id,
      name: 'Cà phê sữa',
      price: 28000,
    );
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();

    expect(await auth.login(nv.id, '5678'), isTrue);
    final o = await db.openOrderFor('Bàn 3', nv.id);
    await db.addVariant(o, p, quantity: 2);
    var items = await db.watchOrderItems(o).first;
    await db.setLinePrice(items.single.id, 20000, reason: 'Khách quen');
    // Món mới cùng loại không cộng vào dòng đã sửa giá.
    await db.addVariant(o, p, quantity: 1);
    items = await db.watchOrderItems(o).first;
    expect(items, hasLength(2));
    final order = await (db.select(
      db.orders,
    )..where((t) => t.id.equals(o))).getSingle();
    expect(order.subtotal, 2 * 20000 + 28000);
    await db.setOrderDiscount(o, amount: 8000);
    await db.payOrder(o, discount: 8000);

    await db.addExpense(kind: 'chi', category: 'Đá', amount: 30000);
    final ex = await db.watchExpenses(DateTime(2000), DateTime(2100)).first;
    expect(ex.single.staffId, nv.id);

    final day = DateTime.now();
    final from = DateTime(day.year, day.month, day.day);
    final to = from.add(const Duration(days: 1));
    final all = await db.activities(from, to);
    final actions = all.map((r) => r.$1.action).toList();
    expect(
      actions,
      containsAll([
        'menu_add',
        'menu_price',
        'item_add',
        'item_price',
        'discount',
        'pay',
        'expense',
      ]),
    );
    final price = all.firstWhere((r) => r.$1.action == 'item_price');
    expect(price.$2, 'Hoa');
    expect(price.$1.tableLabel, 'Bàn 3');
    expect(price.$1.detail, contains('28.000 → 20.000'));
    expect(price.$1.amount, -16000);
    final menu = all.firstWhere((r) => r.$1.action == 'menu_price');
    expect(menu.$2, 'Chủ');
    expect(menu.$1.detail, contains('25.000 → 28.000'));
    // Lọc theo người, theo loại.
    expect(
      (await db.activities(
        from,
        to,
        staffId: chu.id,
      )).every((r) => r.$2 == 'Chủ'),
      isTrue,
    );
    expect(await db.activities(from, to, action: 'pay'), hasLength(1));
    // Xóa đơn thử thì xóa luôn nhật ký.
    await db.wipeTestData();
    expect(await db.activities(from, to), isEmpty);
  });

  testWidgets('giảm giá món: nhập số tiền giảm, không giảm quá giá', (t) async {
    final db = AppDatabase(NativeDatabase.memory());
    final auth = AuthService(db);
    late OrderItem it;
    await t.runAsync(() async {
      final chu = await auth.createStaff(
        name: 'Chủ',
        pin: '1234',
        role: Role.owner,
      );
      await auth.login(chu.id, '1234');
      final cat = (await db.rootCategories()).first;
      final pid = await db.saveProduct(
        categoryId: cat.id,
        name: 'Bạc xỉu',
        price: 25000,
      );
      final p = await (db.select(
        db.products,
      )..where((x) => x.id.equals(pid))).getSingle();
      final o = await db.openOrderFor('Bàn 1', chu.id);
      await db.addVariant(o, p, quantity: 2);
      it = (await db.watchOrderItems(o).first).single;
    });
    await t.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider<AuthService>.value(value: auth),
        ],
        child: MaterialApp(home: Scaffold(body: LineTools(it))),
      ),
    );
    await t.runAsync(() async {
      await t.tap(find.text('Giảm giá món'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    expect(find.text('Số tiền giảm cho 1 món'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '30000');
    await t.pump();
    expect(find.text('Giảm tối đa 25.000đ'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '7000');
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('Lưu'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    final after = await t.runAsync(
      () => (db.select(
        db.orderItems,
      )..where((x) => x.id.equals(it.id))).getSingle(),
    );
    expect(after!.unitPrice, 18000);
    await t.runAsync(db.close);
  });
}
